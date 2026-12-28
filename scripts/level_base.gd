class_name LevelBase
extends TileMapLayer
## Level framework: the level is authored directly in the 2D workspace of
## the Godot editor against the tileset at assets/tiles/tilemap.png (all
## block collisions and one-way platforms are painted per tile in the
## scene's own TileSet) and parsed at runtime: marker tiles on atlas row 9
## declare the spawns. game.gd then instantiates player / minions / boss /
## goal / gates from that data -- fully data-driven, editable with the
## paint tools, no code-built tileset.
##
## Atlas legend (64x64 cells; terrain anywhere, markers on row 9):
##   (0,9) player spawn       (1,9) minion_square spawn
##   (2,9) minion_pentagon    (3,9) boss_circle spawn
##   (4,9) boss-arena gate    (5,9) level goal
##   (6,9) wooden sign (Proj_Additions: no physics, shows a textbox)
##   (7,9) boss_star spawn (v1.6)   (8,9) boss_hexagon spawn (v1.7)

## The ASCII `grid` export is still honoured as a fallback: if a level
## scene has grid rows, they are painted into the tilemap before parsing,
## so old code-driven levels keep working (they paint the legacy
## marker/solid coords, see _paint_grid_to_tiles).

## Wooden-sign texts (v1.7): each sign shows its own line. Outer key =
## level number; inner key = the sign MARKER'S CELL in that level's 2D
## workspace grid (select the sign tile in the editor to read its
## coordinates, e.g. column 4 / row 2 -> Vector2i(4, 2)). A sign whose
## cell has no entry keeps the default text from sign.gd. A new level
## adds one more sub-table with its own cells.
##
## v1.7 (Proj_Additions): level 1's six lines are the spec's text1..text6
## VERBATIM, in order along the player's route: the welcome sign at (4, 2),
## the dash tip at (19, -1), the half-tiles at (41, -2), the square enemy
## at (36, -14), the pentagon enemy at (0, -30) and the boss warning at
## (18, -52) (the spec lists them as text0..text5 against the same six
## cells; the code block names the strings text1..text6).
const TEXT_1 := "Welcome! You may press M and \"View Keybinds\" to understand your movesets. Walk in the arrow direction to continue."
const TEXT_2 := "In this game, besides you typical UP, DOWN, LEFT, RIGHT moves, you may press SHIFT with A or D key to dash quickly towards your chosen direction!"
const TEXT_3 := "These are Half-tiles. They have an extra \"ONE WAY\" property, meaning you can jump on top of Half-tiles to traverse upwards!"
const TEXT_4 := "Here we have our first enemy Square, it is a melee-type enemy. Make sure to keep your distance and try your \"E\" move to defeat him, holding \"S\" will half the enemy's damage."
const TEXT_5 := "Here is a different enemy Pentagon. They are smarter than those barbaric Squares and can shoot ranged projectiles. As expected, these bookworms have stayed up late to revise for so long that they only have a mere 1 HP!"
const TEXT_6 := "Congrats you made it! The final challenge is waiting beyond this field. Just a heads up, some enemies may flash red before an attack, this means the enemy will peform an unblockable attack! DO NOT HOLD \"S\" DURING THIS ATTACK! Anyways, best of luck Triangle :D"
const SIGN_TEXTS := {
	1: {
		Vector2i(4, 2): TEXT_1,
		Vector2i(19, -1): TEXT_2,
		Vector2i(41, -2): TEXT_3,
		Vector2i(36, -14): TEXT_4,
		Vector2i(0, -30): TEXT_5,
		Vector2i(18, -52): TEXT_6,
	},
	2: {},   # level 2: fill with its own sign cells when the map is authored
}

## v1.7 (Proj_Bugs "minions in level 2 purple" / Boss 3): the body colour
## every minion spawned in `level` gets (game.gd overrides the minion's
## own sprite_colour when the tint is not WHITE). Level 1 keeps each
## minion's own green; level 2's minions are PURPLE under the purple star;
## level 3's minions share boss_hexagon's TURQUOISE.
const MINION_TINT_PURPLE := Color(0.55, 0.29, 0.9)
const MINION_TINT_TURQUOISE := Color(0.1, 0.85, 0.78)
const LEVEL_TINTS := {
	1: Color.WHITE,
	2: MINION_TINT_PURPLE,
	3: MINION_TINT_TURQUOISE,
}

const MARKER_PLAYER := Vector2i(0, 9)
const MARKER_SQUARE := Vector2i(1, 9)
const MARKER_PENTAGON := Vector2i(2, 9)
const MARKER_BOSS := Vector2i(3, 9)
const MARKER_GATE := Vector2i(4, 9)
const MARKER_GOAL := Vector2i(5, 9)
const MARKER_SIGN := Vector2i(6, 9)
const MARKER_BOSS_STAR := Vector2i(7, 9)   # level 2's boss_star spawn
const MARKER_BOSS_HEXAGON := Vector2i(8, 9)   # level 3's boss_hexagon spawn
const MARKER_ROW := 9
# legacy coords, used only by the ASCII-grid fallback
const SOLID := Vector2i(0, 0)
const DIRT := Vector2i(1, 0)
const ONE_WAY := Vector2i(2, 0)

signal level_loaded(spawns: Dictionary)

## Grid rows, kept for backwards compatibility with code-driven levels
## (see readme.txt "level data format").
@export var grid: Array[String] = []

func rows() -> Array[String]:
	return grid

var _spawn_cells: Dictionary = {}


func _ready() -> void:
	add_to_group(Constants.GROUP_LEVEL)
	# v4.1.1: the scene's own TileSet is the source of truth (painted
	# collisions and one-ways in the editor); nothing is rebuilt in code
	_register_flip_alternatives()
	_relocate_physicsless_tiles()
	if rows().is_empty() and get_used_cells().is_empty():
		push_warning("Level has no grid data and no painted tiles")
		return
	if not rows().is_empty():
		_paint_grid_to_tiles()
	_parse_tiles()


## Legacy: paint the ASCII grid into the tilemap (terrain only; the ASCII
## legend's spawn letters become marker tiles so both formats share one
## parser).
func _paint_grid_to_tiles() -> void:
	var legacy_marker := {
		"P": MARKER_PLAYER, "s": MARKER_SQUARE, "p": MARKER_PENTAGON,
		"C": MARKER_BOSS, "G": MARKER_GOAL, "|": MARKER_GATE,
	}
	# paint on the scene's first atlas source (v1.4 scenes carry their own
	# single source; older scenes had a code-built source 0)
	var source := _first_source_id()
	for y in range(rows().size()):
		var row: String = rows()[y]
		for x in range(row.length()):
			var cell := Vector2i(x, y)
			match row[x]:
				"#": set_cell(cell, source, SOLID)
				"B": set_cell(cell, source, DIRT)
				"/": set_cell(cell, source, ONE_WAY)
				"|": set_cell(cell, source, MARKER_GATE)
				".": pass
				_:
					if legacy_marker.has(row[x]):
						set_cell(cell, source, legacy_marker[row[x]])


## Proj_Bugs v1.6 (tile rotation): a tile rotated/flipped in the editor is
## stored with flip flags in its alternative id (0x1000..0x6000). The
## atlas source only carries alternative 0 by default, so loading the
## scene reset every rotated cell to its unrotated form. Registering the
## flip alternative ids on every atlas tile BEFORE the layer's data is
## applied makes the flips survive -- for this and any future level
## scene, without touching the saved scene.
func _register_flip_alternatives() -> void:
	if tile_set == null:
		return
	for i in range(tile_set.get_source_count()):
		var source_id := tile_set.get_source_id(i)
		var src := tile_set.get_source(source_id)
		if src is TileSetAtlasSource:
			var atlas_src := src as TileSetAtlasSource
			for t in range(atlas_src.get_tiles_count()):
				var cell := atlas_src.get_tile_id(t)
				for alt_id in [
					Constants.TILE_FLIP_H, Constants.TILE_FLIP_V,
					Constants.TILE_FLIP_HV, Constants.TILE_TRANSPOSE,
					Constants.TILE_TRANS_FLIP_H, Constants.TILE_TRANS_FLIP_V,
					Constants.TILE_TRANS_FLIP_HV,
				]:
					if not atlas_src.has_alternative_tile(cell, alt_id):
						atlas_src.create_alternative_tile(cell, alt_id)


## Source id the scene's TileSet uses for its (only) atlas source.
func _first_source_id() -> int:
	if tile_set == null or tile_set.get_source_count() == 0:
		return 0
	return tile_set.get_source_id(0)


## Parse the painted tiles: terrain stays (it already collides via the
## tileset physics), markers are erased and reported as spawn cells.
func _parse_tiles() -> void:
	_spawn_cells = {
		"player": Vector2i.ZERO, "squares": [], "pentagons": [],
		"boss": Vector2i.ZERO, "boss_star": Vector2i.ZERO,
		"goal": Vector2i.ZERO, "gates": [], "signs": [],
	}
	var marker_map := {
		MARKER_PLAYER: "player", MARKER_SQUARE: "squares",
		MARKER_PENTAGON: "pentagons", MARKER_BOSS: "boss",
		MARKER_GOAL: "goal", MARKER_GATE: "gates",
		MARKER_SIGN: "signs", MARKER_BOSS_STAR: "boss_star",
		MARKER_BOSS_HEXAGON: "boss_hexagon",
	}
	for cell in get_used_cells():
		var atlas := get_cell_atlas_coords(cell)
		if marker_map.has(atlas):
			var key: String = marker_map[atlas]
			if key == "squares" or key == "pentagons" or key == "gates" or key == "signs":
				_spawn_cells[key].append(cell)
			elif key == "boss_star" or key == "boss_hexagon":
				# the boss markers of levels 2 and 3: report them as THE boss
				# cell; game.gd spawns the level's boss scene from
				# BOSS_SCENES[level]
				_spawn_cells["boss"] = cell
			else:
				_spawn_cells[key] = cell
			# markers are editor-only hints: erase them so they do not
			# render in-game
			erase_cell(cell)
	level_loaded.emit(_spawn_cells)


## Cell centre in world coordinates (TileMapLayer is at origin, cell (0,0)'s
## centre is at (32,32) in a 64px tilemap).
func cell_center(cell: Vector2i) -> Vector2:
	return map_to_local(cell)


func world_size() -> Vector2:
	return Vector2(get_used_rect().size * Constants.UNIT)

## Proj_Changes: painted tiles whose atlas tile carries no physics
## (decor, background art) must always layer BEHIND the player sprite.
## Moves every physics-less cell onto a dedicated background
## TileMapLayer child (z_index -1, no collision) so the player and every
## foreground effect always draw above them.
func _relocate_physicsless_tiles() -> void:
	if tile_set == null or tile_set.get_source_count() == 0:
		return
	# v1.5.1 crash fix: TileMapLayer has no collision_layer/collision_mask
	# properties (those belong to TileMap) -- assigning them aborted this
	# function and with it the whole level _ready() chain when the player
	# pressed Start Game. A TileMapLayer with a TileSet whose atlas tiles
	# carry no physics polygons simply collides with nothing, so no
	# collision setup is needed at all.
	var bg := TileMapLayer.new()
	bg.name = "PhysicslessTiles"
	bg.z_index = -1
	bg.tile_set = tile_set
	add_child(bg)
	var moved := 0
	for cell in get_used_cells():
		# marker tiles (atlas row 9) are spawn hints: they are physics-less
		# but must stay on this layer until _parse_tiles() reads and erases
		# them -- relocating them would lose every spawn
		if get_cell_atlas_coords(cell).y == MARKER_ROW:
			continue
		var src_id := get_cell_source_id(cell)
		if src_id == -1:
			continue
		var atlas := get_cell_atlas_coords(cell)
		var source := tile_set.get_source(src_id) as TileSetAtlasSource
		if source == null:
			continue
		var data := source.get_tile_data(atlas, get_cell_alternative_tile(cell)) if source.has_tile(atlas) else null
		if data == null:
			continue
		if data.get_collision_polygons_count(0) > 0:
			continue   # physics tiles stay on the main layer
		# v1.6: carry the alternative id (editor flips/rotations) across --
		# set_cell without it reset the rotation of relocated tiles
		bg.set_cell(cell, src_id, atlas, get_cell_alternative_tile(cell))
		erase_cell(cell)
		moved += 1
	if moved == 0:
		bg.queue_free()
