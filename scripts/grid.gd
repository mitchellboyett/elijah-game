class_name Grid
extends RefCounted
## Shared numbers and helpers for the 8x4 battle board, plus the screen layout.
##
## Column layout (left to right):
##   0-2  Eli's side
##   3-4  neutral ground (both teams may stand here)
##   5-7  enemy side
## Each team can move within a 5x4 area: its own 3 columns + the 2 neutral ones.

const COLS := 8
const ROWS := 4
const PLAYER_MIN_COL := 0
const PLAYER_MAX_COL := 4
const ENEMY_MIN_COL := 3
const ENEMY_MAX_COL := 7

enum Zone { PLAYER, NEUTRAL, ENEMY }


# ================================================================ screen layout
# Every on-screen position lives here, so the whole layout can be tweaked in
# one place. The game draws at 640x360 pixels (see project.godot and
# HOW_IT_WORKS.md) and is scaled up by a whole number (3x on a 1080p screen),
# so keep these numbers whole: half pixels would look blurry or uneven.
#
#   y 0-70     HUD: HP bar, gear, armor perks
#   y 124-252  the board (characters in the back row stick up to about y 80)
#   y 266-312  the hand of 3 Skills
#   y 352      the controls hint

const SCREEN := Vector2(640, 360)

## Size of one panel. Eli's sprite body is 38x65, so he is about two panels
## tall, like Mega Man in Battle Network (characters taller than panels; a
## fighter in the back row overlaps the row behind him, which is fine).
## 8 panels x 56 = 448 px wide, 4 rows x 32 = 128 px tall.
const TILE := Vector2(56, 32)
## Top-left corner of the board. x centres the board: (640 - 448) / 2 = 96.
const ORIGIN := Vector2(96, 124)
## A fighter's position is the middle of its panel; its feet stand this many
## pixels lower (a bit below the middle looks right with tall sprites).
const FEET_Y := 4
## Height (relative to the panel middle) where shots and beams fly.
## Roughly Eli's arm cannon; low enough to still cross small enemies.
const SHOT_Y := -20

# ---- HUD ----
const HUD_MARGIN := 12                        # gap from the screen edges
const HP_BAR := Rect2(48, 10, 160, 10)        # Eli's HP bar
const ARMOR_TEXT_Y := 40                      # first line of the armor perks list
const ARMOR_LINE_GAP := 11                    # gap between armor perk lines
const ROUND_TEXT_Y := 34                      # "ROUND 4 / 10" (top right, under the gear line)
const HAND_POS := Vector2(12, 266)            # top-left of the first Skill box
const HAND_BOX := Vector2(200, 46)            # size of one Skill box
const HAND_GAP := 8                           # space between Skill boxes
const OVERDRIVE_TEXT_Y := 326                 # "OVERDRIVE 3.2s" line under the hand
const CONTROLS_TEXT_Y := 352                  # controls hint at the bottom
const RESULT_BANNER := Rect2(0, 154, 640, 52) # dark band behind VICTORY / DOWNED

# ---- Font sizes (pixels at 640x360; on a 1080p screen they look 3x bigger) ----
const FONT_TINY := 8      # status labels under fighters
const FONT_SMALL := 9     # hints, Skill text, armor perks
const FONT_NORMAL := 11   # HP text, Skill names, damage numbers
const FONT_LARGE := 14    # "ELI" label
const FONT_TITLE := 22    # VICTORY / ELI WAS DOWNED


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
