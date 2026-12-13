class_name Grid
extends RefCounted
## Shared numbers and helpers for the 8x4 battle board.
##
## Column layout (left to right):
##   0-2  Eli's side
##   3-4  neutral ground (both teams may stand here)
##   5-7  enemy side
## Each team can move within a 5x4 area: its own 3 columns + the 2 neutral ones.

const COLS := 8
const ROWS := 4
const TILE := Vector2(52, 30)      # size of one panel, in screen pixels
const ORIGIN := Vector2(32, 120)   # top-left corner of the board on screen

const PLAYER_MIN_COL := 0
const PLAYER_MAX_COL := 4
const ENEMY_MIN_COL := 3
const ENEMY_MAX_COL := 7

enum Zone { PLAYER, NEUTRAL, ENEMY }


## Screen position of the middle of a panel.
static func cell_center(cell: Vector2i) -> Vector2:
	return ORIGIN + Vector2((cell.x + 0.5) * TILE.x, (cell.y + 0.5) * TILE.y)


## The rectangle a panel covers on screen.
static func cell_rect(cell: Vector2i) -> Rect2:
	return Rect2(ORIGIN + Vector2(cell.x * TILE.x, cell.y * TILE.y), TILE)


## Which panel a screen position falls on (may be off the board).
static func pos_to_cell(pos: Vector2) -> Vector2i:
	var local := pos - ORIGIN
	return Vector2i(floori(local.x / TILE.x), floori(local.y / TILE.y))


static func in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.x < COLS and cell.y >= 0 and cell.y < ROWS


static func zone_of(col: int) -> Zone:
	if col <= 2:
		return Zone.PLAYER
	if col <= 4:
		return Zone.NEUTRAL
	return Zone.ENEMY
