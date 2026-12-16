# Menu font

Drop a pixel font here named `pixel_font.ttf` (or `pixel_font.otf`) and every menu uses it
automatically (`scripts/ui/ui_theme.gd`, `PIXEL_FONT_PATHS`). Check its licence allows use in a
commercial game. Until then the menus use Godot's built-in font with smoothing turned off.

The colour symbols and rarity pips are drawn in code (`scripts/ui/color_symbol.gd`,
`scripts/ui/rarity_pips.gd`), so they need no image files.
