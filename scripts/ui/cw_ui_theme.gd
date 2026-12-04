class_name CwUITheme
extends RefCounted

const INK_BLACK := Color("#0B0E14")
const SHADOW_INK := Color(0.03, 0.04, 0.06, 0.92)
const STEEL_DARK := Color("#151B26")
const STEEL_PANEL := Color("#1D2534")
const STEEL_LIGHT := Color("#2B364A")
const PAPER_CREAM := Color("#F4EFE6")
const TEXT_MUTED := Color("#9FB0C7")
const HAZARD_YELLOW := Color("#F5B700")
const SAFETY_ORANGE := Color("#FF6D00")
const VISOR_GREEN := Color("#00E676")
const RADIO_CYAN := Color("#00B0FF")
const ALERT_RED := Color("#FF1744")

const FONT_BLACK_PATH := "res://assets/fonts/Montserrat-Black.otf"
const FONT_BOLD_PATH := "res://assets/fonts/Montserrat-Bold.otf"
const FONT_MONO_PATH := "res://assets/fonts/LiberationMono-Bold.ttf"

static var _font_black: Font = null
static var _font_bold: Font = null
static var _font_mono: Font = null


static func font_black() -> Font:
	if _font_black == null:
		_font_black = ResourceLoader.load(FONT_BLACK_PATH) as Font
		if _font_black == null:
			_font_black = ThemeDB.fallback_font
	return _font_black


static func font_bold() -> Font:
	if _font_bold == null:
		_font_bold = ResourceLoader.load(FONT_BOLD_PATH) as Font
		if _font_bold == null:
			_font_bold = ThemeDB.fallback_font
	return _font_bold


static func font_mono() -> Font:
	if _font_mono == null:
		_font_mono = ResourceLoader.load(FONT_MONO_PATH) as Font
		if _font_mono == null:
			_font_mono = ThemeDB.fallback_font
	return _font_mono


static func chamfer_poly(rect: Rect2, cut: float = 12.0, skew_x: float = 0.0) -> PackedVector2Array:
	var c: float = minf(cut, minf(rect.size.x, rect.size.y) * 0.42)
	var x0: float = rect.position.x
	var y0: float = rect.position.y
	var x1: float = rect.end.x
	var y1: float = rect.end.y
	return PackedVector2Array([
		Vector2(x0 + c + skew_x, y0),
		Vector2(x1 + skew_x, y0),
		Vector2(x1, y1 - c),
		Vector2(x1 - c, y1),
		Vector2(x0, y1),
		Vector2(x0 + skew_x, y0 + c),
	])


static func draw_chamfer_plate(
	ci: CanvasItem,
	rect: Rect2,
	fill: Color,
	border_col: Color = INK_BLACK,
	border_w: float = 3.2,
	cut: float = 12.0,
	shadow_offset: Vector2 = Vector2(5.0, 6.0),
	accent_strip_col: Color = Color(0, 0, 0, 0),
	draw_rivets: bool = true
) -> void:
	if shadow_offset.length_squared() > 0.1:
		var sh_rect := Rect2(rect.position + shadow_offset, rect.size)
		ci.draw_colored_polygon(chamfer_poly(sh_rect, cut), SHADOW_INK)

	var pts: PackedVector2Array = chamfer_poly(rect, cut)
	ci.draw_colored_polygon(pts, fill)

	# Subtle top rim highlight for tactile cartoon depth
	var rim_a := Vector2(rect.position.x + cut + 3.0, rect.position.y + 3.0)
	var rim_b := Vector2(rect.end.x - 4.0, rect.position.y + 3.0)
	ci.draw_line(rim_a, rim_b, Color(1.0, 1.0, 1.0, 0.12), 2.0, true)

	if accent_strip_col.a > 0.05:
		var sx: float = rect.position.x + 5.0
		var sy0: float = rect.position.y + cut + 2.0
		var sy1: float = rect.end.y - 6.0
		if sy1 > sy0:
			ci.draw_rect(Rect2(sx, sy0, 6.0, sy1 - sy0), accent_strip_col)

	if draw_rivets and rect.size.x > 60.0 and rect.size.y > 40.0:
		var r_col := Color(border_col.r, border_col.g, border_col.b, 0.55)
		ci.draw_circle(Vector2(rect.end.x - 10.0, rect.position.y + 10.0), 2.3, r_col)
		ci.draw_circle(Vector2(rect.position.x + 10.0, rect.end.y - 10.0), 2.3, r_col)

	var closed: PackedVector2Array = pts.duplicate()
	closed.append(pts[0])
	ci.draw_polyline(closed, border_col, border_w, true)


static func draw_hazard_bar(
	ci: CanvasItem,
	rect: Rect2,
	col_a: Color = HAZARD_YELLOW,
	col_b: Color = INK_BLACK,
	stripe_w: float = 14.0
) -> void:
	ci.draw_rect(rect, col_b)
	var x: float = rect.position.x - rect.size.y
	var end_x: float = rect.end.x
	while x < end_x:
		var p0 := Vector2(clampf(x, rect.position.x, end_x), rect.end.y)
		var p1 := Vector2(clampf(x + stripe_w, rect.position.x, end_x), rect.end.y)
		var p2 := Vector2(clampf(x + stripe_w + rect.size.y, rect.position.x, end_x), rect.position.y)
		var p3 := Vector2(clampf(x + rect.size.y, rect.position.x, end_x), rect.position.y)
		if p1.x > p0.x or p2.x > p3.x:
			ci.draw_colored_polygon(PackedVector2Array([p0, p1, p2, p3]), col_a)
		x += stripe_w * 2.0
	ci.draw_rect(rect, INK_BLACK, false, 2.5)


static func draw_vector_icon(
	ci: CanvasItem,
	icon_id: StringName,
	center: Vector2,
	radius: float,
	col: Color,
	ink: Color = INK_BLACK
) -> void:
	match icon_id:
		&"play":
			var pts := PackedVector2Array([
				center + Vector2(-radius * 0.45, -radius * 0.65),
				center + Vector2(radius * 0.72, 0.0),
				center + Vector2(-radius * 0.45, radius * 0.65),
			])
			ci.draw_colored_polygon(pts, col)
			var c_pts := pts.duplicate()
			c_pts.append(pts[0])
			ci.draw_polyline(c_pts, ink, 2.2, true)
		&"bolt":
			var pts := PackedVector2Array([
				center + Vector2(radius * 0.15, -radius * 0.85),
				center + Vector2(-radius * 0.50, radius * 0.08),
				center + Vector2(0.0, radius * 0.08),
				center + Vector2(-radius * 0.18, radius * 0.85),
				center + Vector2(radius * 0.52, -radius * 0.12),
				center + Vector2(0.02, -radius * 0.12),
			])
			ci.draw_colored_polygon(pts, col)
			var c_pts := pts.duplicate()
			c_pts.append(pts[0])
			ci.draw_polyline(c_pts, ink, 2.0, true)
		&"helmet":
			ci.draw_circle(center + Vector2(0.0, -radius * 0.05), radius * 0.72, ink)
			ci.draw_circle(center + Vector2(0.0, -radius * 0.05), radius * 0.58, col)
			var visor := Rect2(center + Vector2(-radius * 0.42, -radius * 0.22), Vector2(radius * 0.84, radius * 0.42))
			ci.draw_rect(visor, INK_BLACK)
			ci.draw_rect(Rect2(visor.position + Vector2(2.5, 2.5), visor.size - Vector2(5.0, 5.0)), VISOR_GREEN)
		&"radio":
			var box := Rect2(center + Vector2(-radius * 0.44, -radius * 0.25), Vector2(radius * 0.88, radius * 0.95))
			ci.draw_rect(box, col)
			ci.draw_rect(box, ink, false, 2.4)
			ci.draw_line(center + Vector2(radius * 0.22, -radius * 0.25), center + Vector2(radius * 0.22, -radius * 0.85), ink, 3.0)
			ci.draw_circle(center + Vector2(radius * 0.22, -radius * 0.88), 3.0, HAZARD_YELLOW)
			ci.draw_arc(center + Vector2(radius * 0.22, -radius * 0.85), radius * 0.42, -PI * 0.35, PI * 0.25, 8, RADIO_CYAN, 2.2)
		&"crew":
			for off_x: float in [-radius * 0.48, radius * 0.48]:
				ci.draw_circle(center + Vector2(off_x, -radius * 0.22), radius * 0.26, col.darkened(0.2))
				ci.draw_arc(center + Vector2(off_x, radius * 0.55), radius * 0.34, PI, TAU, 10, col.darkened(0.2), 4.0)
			ci.draw_circle(center + Vector2(0.0, -radius * 0.32), radius * 0.32, col)
			ci.draw_circle(center + Vector2(0.0, -radius * 0.32), radius * 0.32, ink, false, 2.0)
			ci.draw_arc(center + Vector2(0.0, radius * 0.60), radius * 0.42, PI, TAU, 12, col, 5.5)
		&"wrench":
			ci.draw_line(center + Vector2(-radius * 0.55, radius * 0.55), center + Vector2(radius * 0.38, -radius * 0.38), ink, 7.5)
			ci.draw_line(center + Vector2(-radius * 0.55, radius * 0.55), center + Vector2(radius * 0.38, -radius * 0.38), col, 4.5)
			ci.draw_circle(center + Vector2(radius * 0.42, -radius * 0.42), radius * 0.34, col)
			ci.draw_circle(center + Vector2(radius * 0.52, -radius * 0.52), radius * 0.16, STEEL_DARK)
		&"flashlight":
			var body := PackedVector2Array([
				center + Vector2(-radius * 0.68, -radius * 0.18),
				center + Vector2(radius * 0.15, -radius * 0.18),
				center + Vector2(radius * 0.45, -radius * 0.42),
				center + Vector2(radius * 0.45, radius * 0.42),
				center + Vector2(radius * 0.15, radius * 0.18),
				center + Vector2(-radius * 0.68, radius * 0.18),
			])
			ci.draw_colored_polygon(body, col)
			var c_b := body.duplicate()
			c_b.append(body[0])
			ci.draw_polyline(c_b, ink, 2.2, true)
			ci.draw_line(center + Vector2(radius * 0.58, -radius * 0.28), center + Vector2(radius * 0.88, -radius * 0.45), HAZARD_YELLOW, 2.5)
			ci.draw_line(center + Vector2(radius * 0.58, radius * 0.28), center + Vector2(radius * 0.88, radius * 0.45), HAZARD_YELLOW, 2.5)
		&"plug":
			var b := Rect2(center + Vector2(-radius * 0.25, -radius * 0.42), Vector2(radius * 0.52, radius * 0.84))
			ci.draw_rect(b, col)
			ci.draw_rect(b, ink, false, 2.2)
			ci.draw_line(center + Vector2(radius * 0.27, -radius * 0.20), center + Vector2(radius * 0.72, -radius * 0.20), HAZARD_YELLOW, 3.5)
			ci.draw_line(center + Vector2(radius * 0.27, radius * 0.20), center + Vector2(radius * 0.72, radius * 0.20), HAZARD_YELLOW, 3.5)
			ci.draw_line(center + Vector2(-radius * 0.75, 0.0), center + Vector2(-radius * 0.25, 0.0), ink, 4.0)
		&"fuse":
			var f := Rect2(center + Vector2(-radius * 0.65, -radius * 0.26), Vector2(radius * 1.30, radius * 0.52))
			ci.draw_rect(f, PAPER_CREAM)
			ci.draw_rect(Rect2(f.position, Vector2(radius * 0.28, f.size.y)), col)
			ci.draw_rect(Rect2(Vector2(f.end.x - radius * 0.28, f.position.y), Vector2(radius * 0.28, f.size.y)), col)
			ci.draw_rect(f, ink, false, 2.2)
		&"battery":
			var r := Rect2(center + Vector2(-radius * 0.52, -radius * 0.48), Vector2(radius * 1.04, radius * 0.96))
			ci.draw_rect(r, col)
			ci.draw_rect(r, ink, false, 2.4)
			ci.draw_rect(Rect2(center + Vector2(-radius * 0.22, -radius * 0.68), Vector2(radius * 0.44, radius * 0.20)), HAZARD_YELLOW)
		&"exit":
			var d := Rect2(center + Vector2(-radius * 0.52, -radius * 0.65), Vector2(radius * 0.75, radius * 1.3))
			ci.draw_rect(d, STEEL_LIGHT)
			ci.draw_rect(d, ink, false, 2.4)
			ci.draw_line(center + Vector2(-radius * 0.05, 0.0), center + Vector2(radius * 0.72, 0.0), col, 3.5)
			ci.draw_line(center + Vector2(radius * 0.42, -radius * 0.26), center + Vector2(radius * 0.72, 0.0), col, 3.5)
			ci.draw_line(center + Vector2(radius * 0.42, radius * 0.26), center + Vector2(radius * 0.72, 0.0), col, 3.5)
