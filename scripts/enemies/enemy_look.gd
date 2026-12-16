class_name EnemyLook
extends RefCounted
## Placeholder drawings for enemies until there's art: Clunks are boxy and
## orange, Amalgamites blobby and purple, bosses big. Each shows its initials,
## an HP bar, and its pose (winding up "!", recovering "...", underground,
## stealthed). The "look" and "size" keys in enemy_ai.gd pick the shape.
##
## These are static functions that draw ON the enemy (e.draw_rect...), called
## from the enemy's draw_body(), so (0, 0) is the middle of its panel and its
## feet stand on y = Grid.FEET_Y.

const DEFAULT_SIZE := Vector2(22, 22)
const HP_BAR_WIDTH := 28.0
const WINDUP_COLOR := Color(1, 0.25, 0.2)


## How big the placeholder body is ("size" in enemy_ai.gd).
static func body_size(e: Enemy) -> Vector2:
	var size_value = e.def.get("size", null)
	if size_value is Array and size_value.size() >= 2:
		return Vector2(float(size_value[0]), float(size_value[1]))
	return DEFAULT_SIZE


static func draw(e: Enemy, col: Color) -> void:
	var size := body_size(e)
	var feet := float(Grid.FEET_Y)
	if e.is_burrowed():
		# Underground: just a mound of dirt where it went down.
		e.draw_circle(Vector2(0, feet - 2), size.x * 0.4, Color(0.35, 0.25, 0.2, 0.8))
		return
	if e.pose == "squat":
		size.y -= 4.0   # crouching before a hop
	if e.has_status("stealth"):
		col.a = 0.25    # stealthed: a shimmering outline
	var top := feet - size.y
	var rect := Rect2(-size.x / 2.0, top, size.x, size.y)
	var look := String(e.def.get("look", "box" if e.faction == "clunk" else "blob"))
	match look:
		"boss":
			_draw_boss(e, rect, col)
		"box", "turret", "tall", "wide":
			_draw_clunk(e, rect, col, look)
		_:
			_draw_amalgamite(e, rect, col, look)
	# Initials in the middle, so every enemy can be told apart.
	var font := ThemeDB.fallback_font
	var text_col := Color(0.05, 0.05, 0.08, col.a)
	e.draw_string(font, Vector2(-20, top + size.y / 2.0 + 3.0), e.initials, HORIZONTAL_ALIGNMENT_CENTER, 40, Grid.FONT_TINY, text_col)
	_draw_hp_bar(e, top - 7.0)
	_draw_pose(e, top - 9.0)
	if not e.hand_cards.is_empty():
		_draw_hand(e, top - 22.0)


static func _draw_clunk(e: Enemy, rect: Rect2, col: Color, look: String) -> void:
	e.draw_rect(rect, col)
	e.draw_rect(rect, col.darkened(0.45), false, 1.0)
	# Little feet / treads.
	e.draw_rect(Rect2(rect.position.x - 2, rect.end.y - 5, 4, 5), col.darkened(0.35))
	e.draw_rect(Rect2(rect.end.x - 2, rect.end.y - 5, 4, 5), col.darkened(0.35))
	if look == "turret":
		# A barrel pointing at Eli.
		e.draw_rect(Rect2(rect.position.x - 8, rect.position.y + rect.size.y * 0.35, 8, 4), col.darkened(0.3))
	# One eye facing left (toward Eli). Red and blinking while winding up.
	var eye := Color(1, 0.9, 0.3, col.a)
	if e.pose == "windup" and int(e.pose_time * 16.0) % 2 == 0:
		eye = WINDUP_COLOR
	e.draw_rect(Rect2(rect.position.x + 3, rect.position.y + 4, 7, 4), eye)


static func _draw_amalgamite(e: Enemy, rect: Rect2, col: Color, look: String) -> void:
	var center := rect.get_center()
	var r := minf(rect.size.x, rect.size.y) * 0.5
	match look:
		"worm":
			# A row of segments.
			var seg := rect.size.x / 4.0
			for k in 3:
				e.draw_circle(Vector2(rect.position.x + seg * (k + 1), center.y + (k % 2) * 2.0), rect.size.y * 0.45, col.darkened(0.08 * k))
		"bird", "moth":
			e.draw_circle(center, r * 0.6, col)
			# Wings.
			var wing := col.darkened(0.2)
			e.draw_colored_polygon(PackedVector2Array([center, center + Vector2(rect.size.x * 0.5, -r), center + Vector2(rect.size.x * 0.4, r * 0.3)]), wing)
			e.draw_colored_polygon(PackedVector2Array([center, center + Vector2(-rect.size.x * 0.5, -r), center + Vector2(-rect.size.x * 0.4, r * 0.3)]), wing)
		"plant":
			e.draw_circle(center + Vector2(0, r * 0.3), r * 0.8, col)
			for k in 3:
				var leaf := center + Vector2(-r * 0.6 + r * 0.6 * k, -r * 0.6)
				e.draw_circle(leaf, r * 0.35, Color(0.4, 0.8, 0.4, col.a))
		_:
			# A lumpy blob: three overlapping circles.
			e.draw_circle(center + Vector2(0, r * 0.2), r, col)
			e.draw_circle(center + Vector2(-r * 0.6, -r * 0.3), r * 0.55, col.darkened(0.1))
			e.draw_circle(center + Vector2(r * 0.5, -r * 0.4), r * 0.45, col.lightened(0.1))
	# An eye on the side facing Eli.
	var eye := Color(1, 1, 1, col.a)
	if e.pose == "windup" and int(e.pose_time * 16.0) % 2 == 0:
		eye = WINDUP_COLOR
	e.draw_circle(center + Vector2(-r * 0.45, -r * 0.2), 2.5, eye)


static func _draw_boss(e: Enemy, rect: Rect2, col: Color) -> void:
	if e.faction == "hybrid":
		# The Facsimile wears Eli's colours: tech half and magic half. During a
		# stance change, the half taking over glows.
		var left := Rect2(rect.position, Vector2(rect.size.x / 2.0, rect.size.y))
		var right := Rect2(rect.position + Vector2(rect.size.x / 2.0, 0), Vector2(rect.size.x / 2.0, rect.size.y))
		var tech := e.tech_tint
		var magic := e.magic_tint
		if col == Color.WHITE:
			tech = col   # hit flash
			magic = col
		if e.pose == "stance":
			var next_name := ""
			if not e.stances.is_empty():
				next_name = String(e.stances[(e.stance_index + 1) % e.stances.size()].get("name", ""))
			if next_name == "TECH":
				tech = tech.lightened(0.5)
			else:
				magic = magic.lightened(0.5)
		e.draw_rect(left, tech)
		e.draw_rect(right, magic)
		e.draw_line(Vector2(0, rect.position.y), Vector2(0, rect.end.y), Color(1, 1, 1, 0.8), 1.0)
	else:
		e.draw_rect(rect, col)
		e.draw_rect(Rect2(rect.position + Vector2(3, 3), rect.size - Vector2(6, 6)), col.darkened(0.25), false, 2.0)
	e.draw_rect(rect, Color(0, 0, 0, 0.6), false, 1.0)
	# Visor.
	var eye := Color(1, 0.9, 0.3)
	if e.pose == "windup" and int(e.pose_time * 16.0) % 2 == 0:
		eye = WINDUP_COLOR
	e.draw_rect(Rect2(rect.position.x + 3, rect.position.y + 6, rect.size.x * 0.45, 4), eye)
	if e.pose == "phase":
		e.draw_rect(rect.grow(3), Color(1, 0.3, 0.3, 0.8), false, 2.0)


static func _draw_hp_bar(e: Enemy, y: float) -> void:
	var font := ThemeDB.fallback_font
	var ratio := clampf(float(e.hp) / float(maxi(e.max_hp, 1)), 0.0, 1.0)
	var bar := Rect2(-HP_BAR_WIDTH / 2.0, y, HP_BAR_WIDTH, 3)
	e.draw_rect(bar, Color(0.15, 0.15, 0.2))
	e.draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), Color(1, 0.35, 0.35) if ratio < 0.3 else Color(0.95, 0.85, 0.35))
	e.draw_string(font, Vector2(-20, y - 1), str(e.hp), HORIZONTAL_ALIGNMENT_CENTER, 40, Grid.FONT_TINY, Color.WHITE)


static func _draw_pose(e: Enemy, y: float) -> void:
	var font := ThemeDB.fallback_font
	match e.pose:
		"windup", "stance":
			e.draw_string(font, Vector2(-20, y - 8), "!", HORIZONTAL_ALIGNMENT_CENTER, 40, Grid.FONT_NORMAL, Color(1, 0.9, 0.3))
		"recover":
			e.draw_string(font, Vector2(-20, y - 8), "...", HORIZONTAL_ALIGNMENT_CENTER, 40, Grid.FONT_NORMAL, Color(0.7, 0.8, 1.0))


## The Facsimile's next Skills, leftmost first. The one it's playing right now
## floats up above the row and glows during its tell.
static func _draw_hand(e: Enemy, y: float) -> void:
	var font := ThemeDB.fallback_font
	var shown := mini(Enemy.HAND_SHOWN, e.hand_queue.size())
	var box_w := 34.0
	var x0 := -box_w * shown / 2.0
	for k in shown:
		var card: Dictionary = e.hand_cards[e.hand_queue[k]]
		var box := Rect2(x0 + k * box_w, y - 10.0, box_w - 2.0, 9.0)
		_draw_card_box(e, font, box, String(card["name"]), false)
	if e.hand_glow > 0.0 and e.hand_playing != "":
		var lifted := Rect2(-box_w / 2.0, y - 22.0, box_w - 2.0, 9.0)
		_draw_card_box(e, font, lifted, e.hand_playing, true)


static func _draw_card_box(e: Enemy, font: Font, box: Rect2, card_name: String, glow: bool) -> void:
	e.draw_rect(box, Color(0.5, 0.2, 0.45, 0.95) if glow else Color(0.1, 0.1, 0.18, 0.85))
	e.draw_rect(box, Color(1, 0.5, 0.9) if glow else Color(0.5, 0.5, 0.6), false, 1.0)
	e.draw_string(font, box.position + Vector2(1, 8), card_name.substr(0, 7), HORIZONTAL_ALIGNMENT_LEFT, box.size.x - 2.0, Grid.FONT_TINY, Color.WHITE)
