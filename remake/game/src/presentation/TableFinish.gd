extends RefCounted
## Artwork for the two optional finishes. All coordinates are local paint coordinates.
const PAPER := preload("res://assets/finishes/imprint.svg")
const LACQUER := preload("res://assets/finishes/lacquer.svg")
const INK_SLIP := preload("res://assets/finishes/ink-slip.svg")
const INLAID_SLIP := preload("res://assets/finishes/inlaid-slip.svg")
const VERMILION := Color("#953d30")
const INK := Color("#343a34")
const PEARL := Color("#ebdfbe")
const SHELL := Color("#a8dfd1")

static func slip(quality: String, margin: float = 0.0, tint := Color.WHITE) -> StyleBoxTexture:
	var box := StyleBoxTexture.new()
	box.texture = INK_SLIP if quality == "soft_smooth" and margin == 0.0 else INLAID_SLIP
	box.modulate_color = tint
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		box.set_texture_margin(side, 15)
		box.set_content_margin(side, margin)
	return box

static func token(canvas: CanvasItem, quality: String, rect: Rect2, tint: Color, inlaid: bool = false) -> void:
	canvas.draw_texture_rect(PAPER if quality == "soft_smooth" and not inlaid else LACQUER, rect, false, tint)

# A dry print leaves two travelling strokes. The lacquer finish opens a fan of shell
# slivers. Both are drawn from event progress and have no simulation or input state.
static func flourish(canvas: CanvasItem, quality: String, center: Vector2, span: float, phase: float, opacity := 1.0) -> void:
	var t := clampf(phase, 0.0, 1.0)
	var fade := sin(PI * t) * opacity
	if fade < 0.01: return
	if quality == "soft_smooth":
		for side in [-1.0, 1.0]:
			var tip := center + Vector2(side * span * (0.62 + 0.38 * t), -span * 0.20)
			var heel := tip + Vector2(-side * span * 0.23 * (1.0 - t), span * 0.09)
			canvas.draw_line(heel, tip, Color("#e9c6a2", fade), 2.4, true)
			canvas.draw_line(heel + Vector2(0, 3), tip.lerp(heel, 0.48) + Vector2(0, 3), Color("#c77a60", fade), 1.0, true)
		return
	for i in 7:
		var angle := -PI * 0.5 + (i - 3.0) * (0.10 + 0.22 * t)
		var direction := Vector2.from_angle(angle)
		var normal := direction.orthogonal()
		var tip := center + direction * span * (0.64 + 0.36 * t)
		var base := tip - direction * span * (0.14 + 0.11 * (1.0 - t))
		var width := span * 0.037
		canvas.draw_colored_polygon(PackedVector2Array([tip, base + normal * width, base - direction * width, base - normal * width]), Color(SHELL if i % 2 == 0 else PEARL, fade))
