extends Control
## 新中式茶馆氛围背景：深翠玉石径向漫光 + 极简暗金回纹边角装饰。零外部贴图、零卡顿。
const MotionConfig = preload("res://src/presentation/MotionConfig.gd")
const Finish := preload("res://src/presentation/TableFinish.gd")
static var _jade_glow: GradientTexture2D
var table_background := false:
	set(value):
		table_background = value
		queue_redraw()
var _detail: bool = MotionConfig.value("fx", "backdrop_detail")
var _soft := false
var _finish_panel: StyleBoxTexture

func _ready() -> void:
	apply_quality(MotionConfig.current_quality)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)

func apply_quality(value: String) -> void:
	var detail: bool = MotionConfig.value("fx", "backdrop_detail", false, value)
	var soft := MotionConfig.is_soft(value)
	if detail != _detail or soft != _soft:
		_detail = detail
		_soft = soft
		_finish_panel = Finish.slip(value) if soft else null
		queue_redraw()

func _draw() -> void:
	if size.x < 2.0 or size.y < 2.0:
		return
	var outer := Rect2(Vector2(10.0, 10.0), size - Vector2(20.0, 20.0))
	if _soft and not table_background:
		draw_rect(Rect2(Vector2.ZERO, size), Color("#2a3232") if not _detail else Color("#12222c"))
		draw_style_box(_finish_panel, outer)
		return
	if not _detail and not table_background:
		draw_rect(Rect2(Vector2.ZERO, size), Color("#0b1c17"), true)
		draw_rect(outer, Color(0.78, 0.64, 0.35, 0.18), false, 1.0)
		return
	# 1. 深墨翠基底（牌桌模式略提亮，避免普通流畅/精致档桌外发黑）
	draw_rect(Rect2(Vector2.ZERO, size), Color("#152c25") if table_background else Color("#081512"), true)
	# 2. 柔和顶灯径向翡翠漫射晕
	if _jade_glow == null:
		var ramp := Gradient.new()
		ramp.offsets = PackedFloat32Array([0.0, 0.33, 0.67, 1.0])
		ramp.colors = PackedColorArray([Color("#2c4f40"), Color("#1f4235"), Color("#153028"), Color("#0f221d")])
		_jade_glow = GradientTexture2D.new()
		_jade_glow.width = 128
		_jade_glow.height = 128
		_jade_glow.use_hdr = true
		_jade_glow.fill = GradientTexture2D.FILL_RADIAL
		_jade_glow.fill_from = Vector2(0.5, 0.36)
		_jade_glow.fill_to = Vector2(0.5, 1.0)
		_jade_glow.gradient = ramp
	draw_texture_rect(_jade_glow, Rect2(Vector2.ZERO, size), false)
	if table_background: return
	# 3. 底部轻微收暗压重，突出前景卡片层次
	draw_rect(Rect2(0, size.y * 0.78, size.x, size.y * 0.22), Color(0.02, 0.06, 0.05, 0.28), true)
	# 4. 极淡中式丝绸竖格暗纹（仅左右留白边缘）
	var silk := Color(0.75, 0.88, 0.80, 0.028)
	for side_x in [36.0, 56.0, size.x - 56.0, size.x - 36.0]:
		draw_line(Vector2(side_x, 22.0), Vector2(side_x, size.y - 22.0), silk, 1.0, true)
	# 5. 极细鎏金双边框
	var inner := Rect2(Vector2(15.0, 15.0), size - Vector2(30.0, 30.0))
	draw_rect(outer, Color(0.78, 0.64, 0.35, 0.18), false, 1.2)
	draw_rect(inner, Color(0.78, 0.64, 0.35, 0.08), false, 1.0)
	# 6. 四角精致中式回纹折角
	var gold := Color(0.88, 0.73, 0.42, 0.32)
	var arm := 26.0
	var inset := 10.0
	var corners := [
		[Vector2(inset, inset), Vector2(1, 0), Vector2(0, 1)],
		[Vector2(size.x - inset, inset), Vector2(-1, 0), Vector2(0, 1)],
		[Vector2(inset, size.y - inset), Vector2(1, 0), Vector2(0, -1)],
		[Vector2(size.x - inset, size.y - inset), Vector2(-1, 0), Vector2(0, -1)],
	]
	for c in corners:
		var p: Vector2 = c[0]
		var dx: Vector2 = c[1]
		var dy: Vector2 = c[2]
		draw_line(p, p + dx * arm, gold, 2.0, true)
		draw_line(p, p + dy * arm, gold, 2.0, true)
		var q := p + dx * 6.0 + dy * 6.0
		draw_line(q, q + dx * 12.0, Color(gold.r, gold.g, gold.b, 0.55), 1.2, true)
		draw_line(q, q + dy * 12.0, Color(gold.r, gold.g, gold.b, 0.55), 1.2, true)
