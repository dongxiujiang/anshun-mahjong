extends Control
## 牌桌教学实操叠加层：顶部操作提示条 + 多种组合图解弹窗 + 通关结算面板。

const UI := preload("res://src/app/AppTheme.gd")
const TileArt := preload("res://src/presentation/TileArt.gd")
const Catalog := preload("res://src/domain/TileCatalog.gd")
const TutorialPanel := preload("res://src/app/TutorialPanel.gd")
const Stages := preload("res://src/tutorial/TutorialStages.gd")
const Settlement := preload("res://src/app/SettlementView.gd")

signal replay_requested()
signal next_stage_requested(next_stage_id: String)
signal exit_to_map_requested()

var _guide_bar := PanelContainer.new()
var _title_label: Label
var _step_label: Label
var _prompt_label: Label
var _stage_tiles := HBoxContainer.new()

var _examples_modal := Control.new()
var _examples_body := VBoxContainer.new()

var _clear_modal := Control.new()
var clear_shade := ColorRect.new()
var _clear_panel := Settlement.new()
var _peek_return: Button
var _next_button: Button

var _stage: Dictionary = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 18

	_build_guide_bar()
	_build_examples_modal()
	_build_clear_modal()
	resized.connect(_fit_clear_panel)
	hide()


func _build_guide_bar() -> void:
	_guide_bar.offset_top = 48.0
	_guide_bar.offset_bottom = 114.0
	_guide_bar.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_guide_bar.add_theme_stylebox_override("panel", UI.elevated_card(Color("#0f2b23eb"), 10, 7, UI.GOLD_BORDER, 1, 6))
	add_child(_guide_bar)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_guide_bar.add_child(row)

	_stage_tiles.add_theme_constant_override("separation", 3)
	_stage_tiles.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_stage_tiles.hide()
	row.add_child(_stage_tiles)

	var text_col := VBoxContainer.new()
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.add_theme_constant_override("separation", 2)
	row.add_child(text_col)

	var meta_row := HBoxContainer.new()
	meta_row.add_theme_constant_override("separation", 8)
	_title_label = UI.label("", 15, UI.GOLD_BRIGHT)
	_title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meta_row.add_child(_title_label)
	_step_label = UI.label("", 14, Color("#89f0bd"))
	meta_row.add_child(_step_label)
	text_col.add_child(meta_row)

	_prompt_label = UI.label("", 15, UI.INK)
	_prompt_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_col.add_child(_prompt_label)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 6)
	var btn_ex := UI.button("牌型示例", _open_examples)
	btn_ex.custom_minimum_size.y = 38
	btn_ex.add_theme_font_size_override("font_size", 14)
	var btn_retry := UI.button("重玩", func(): replay_requested.emit())
	btn_retry.custom_minimum_size.y = 38
	btn_retry.add_theme_font_size_override("font_size", 14)
	var btn_back := UI.button("关卡", func(): exit_to_map_requested.emit())
	btn_back.custom_minimum_size.y = 38
	btn_back.add_theme_font_size_override("font_size", 14)
	actions.add_child(btn_ex)
	actions.add_child(btn_retry)
	actions.add_child(btn_back)
	row.add_child(actions)


func guide_bar() -> Control:
	return _guide_bar


func fit_guide(badge_left: float) -> void:
	const GUIDE_WIDTH := 820.0
	var right := minf((size.x + GUIDE_WIDTH) * 0.5, badge_left - global_position.x - 8.0)
	_guide_bar.offset_left = maxf(0.0, right - GUIDE_WIDTH)
	_guide_bar.offset_right = right


func _build_examples_modal() -> void:
	_examples_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_examples_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	_examples_modal.hide()
	add_child(_examples_modal)

	var shade := ColorRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.0, 0.0, 0.0, 0.58)
	_examples_modal.add_child(shade)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_examples_modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(760, 420)
	panel.add_theme_stylebox_override("panel", UI.elevated_card(Color("#122b24"), 14, 16, UI.GOLD_BORDER, 2, 10))
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	var head := HBoxContainer.new()
	var htitle := UI.label("多种组合图解对比", 20, UI.GOLD_BRIGHT)
	htitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(htitle)
	head.add_child(UI.button("继续练习", func(): _examples_modal.hide(), true))
	vbox.add_child(head)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(720, 320)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)

	_examples_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_examples_body)


func _build_clear_modal() -> void:
	_clear_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_clear_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	_clear_modal.hide()
	add_child(_clear_modal)

	_clear_modal.add_child(clear_shade)
	clear_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	clear_shade.color = Color(0.0, 0.0, 0.0, 0.52)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_clear_modal.add_child(center)
	center.add_child(_clear_panel)
	_peek_return = UI.button("返回结算", return_from_peek, true)
	add_child(_peek_return)
	_peek_return.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_peek_return.offset_left = -156
	_peek_return.offset_top = 68
	_peek_return.offset_right = -8
	_peek_return.offset_bottom = 118
	_peek_return.hide()


func begin_stage(stage: Dictionary) -> void:
	_stage = stage
	_examples_modal.hide()
	_clear_modal.hide()
	_peek_return.hide()
	_guide_bar.show()
	_title_label.text = "教学第 %d 关 · %s" % [int(stage.get("index", 0)), str(stage.get("title", ""))]
	_step_label.text = ""
	_prompt_label.text = "准备牌桌中…"
	for child in _examples_body.get_children():
		_examples_body.remove_child(child)
		child.queue_free()
	var examples: Array = stage.get("examples", [])
	_examples_body.add_child(TutorialPanel.build_examples_box(examples))
	_refresh_stage_tiles(stage)
	show()


func _refresh_stage_tiles(stage: Dictionary) -> void:
	for child in _stage_tiles.get_children():
		_stage_tiles.remove_child(child)
		child.queue_free()
	var picks: Array[String] = []
	var title_text := str(stage.get("title", ""))
	if title_text.contains("鸡"):
		picks = ["tiao1", "tiao2"]
	else:
		var examples: Array = stage.get("examples", [])
		if not examples.is_empty() and examples[0] is Dictionary:
			var ex0: Dictionary = examples[0]
			var win_t := str(ex0.get("win_tile", ""))
			if Catalog.valid_value(win_t) and not picks.has(win_t):
				picks.append(win_t)
			for meld in ex0.get("melds", []):
				if meld is Dictionary:
					var mt := str(meld.get("tile", ""))
					if Catalog.valid_value(mt) and not picks.has(mt) and picks.size() < 3:
						picks.append(mt)
			var src_tiles: Array = ex0.get("tiles", ex0.get("hand", []))
			for raw in src_tiles:
				var v := str(raw)
				if Catalog.valid_value(v) and not picks.has(v) and picks.size() < 3:
					picks.append(v)
	for v in picks:
		var tex := TileArt.face(v)
		if tex == null:
			continue
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(26, 36)
		card.add_theme_stylebox_override("panel", UI.card(Color("#f4ecd8"), 4, 2, UI.GOLD_BORDER, 1))
		var icon := TextureRect.new()
		icon.texture = tex
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		card.add_child(icon)
		_stage_tiles.add_child(card)
	_stage_tiles.visible = _stage_tiles.get_child_count() > 0


func apply_step(info: Dictionary) -> void:
	_step_label.text = "步骤 %d / %d" % [int(info.get("step_index", 1)), int(info.get("total_steps", 1))]
	_prompt_label.text = str(info.get("prompt", ""))


func show_cleared(summary: Dictionary, settlement: Dictionary) -> void:
	var passed: bool = bool(summary.get("passed", false))
	var title := "%s · 教学第 %d 关" % ["✓ 本关通关" if passed else "牌局结束", int(_stage.get("index", 0))]
	var next_id := Stages.next_stage_id(str(_stage.get("id", "")))
	var next := next_stage_requested.emit.bind(next_id) if passed and not next_id.is_empty() else Callable()
	_clear_panel.show_result(settlement, "solo", exit_to_map_requested.emit, next, null, true, _peek_clear,
		Callable(), Callable(), {"title": title, "replay": replay_requested.emit})
	_next_button = _clear_panel.next_button
	_clear_panel._details.get_child(0).minimum_size_changed.connect(_fit_clear_panel)
	_guide_bar.hide()
	_clear_modal.show()
	_fit_clear_panel()


func _fit_clear_panel() -> void:
	if not _clear_modal.visible or not is_instance_valid(_clear_panel._details):
		return
	_clear_panel.custom_minimum_size.x = minf(size.x - 24.0, maxf(620.0, size.x * 0.42))
	var details := _clear_panel._details
	var chrome := _clear_panel.content_height() - details.custom_minimum_size.y
	details.custom_minimum_size.y = minf(details.get_child(0).get_combined_minimum_size().y,
		maxf(80.0, size.y - chrome - 24.0))


func _peek_clear() -> void:
	_clear_modal.hide()
	_peek_return.show()
	UI.focus_later(_peek_return)


func return_from_peek() -> bool:
	if not _peek_return.is_visible_in_tree():
		return false
	_peek_return.hide()
	_clear_modal.show()
	_fit_clear_panel()
	UI.focus_later(_clear_panel.peek_button)
	return true


func _open_examples() -> void:
	_examples_modal.show()
