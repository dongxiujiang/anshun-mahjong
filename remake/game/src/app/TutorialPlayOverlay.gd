extends Control
## 牌桌教学实操叠加层：顶部操作提示条 + 多种组合图解弹窗 + 通关结算面板。

const UI := preload("res://src/app/AppTheme.gd")
const TileArt := preload("res://src/presentation/TileArt.gd")
const Catalog := preload("res://src/domain/TileCatalog.gd")
const TutorialPanel := preload("res://src/app/TutorialPanel.gd")
const DeckBuilder := preload("res://src/tutorial/TutorialDeckBuilder.gd")
const Stages := preload("res://src/tutorial/TutorialStages.gd")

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
var _clear_title: Label
var _clear_detail: Label
var _clear_items := VBoxContainer.new()
var _next_button: Button

var _stage: Dictionary = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 18

	_build_guide_bar()
	_build_examples_modal()
	_build_clear_modal()
	hide()


func _build_guide_bar() -> void:
	_guide_bar.anchor_left = 0.5
	_guide_bar.anchor_right = 0.5
	_guide_bar.anchor_top = 0.0
	_guide_bar.anchor_bottom = 0.0
	_guide_bar.offset_left = -410.0
	_guide_bar.offset_right = 410.0
	_guide_bar.offset_top = 48.0
	_guide_bar.offset_bottom = 114.0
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

	var shade := ColorRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.0, 0.0, 0.0, 0.52)
	_clear_modal.add_child(shade)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_clear_modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(540, 260)
	panel.add_theme_stylebox_override("panel", UI.elevated_card(Color("#14332a"), 14, 18, UI.GOLD_BRIGHT, 2, 12))
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	_clear_title = UI.label("✓ 本关通关！", 24, UI.GOLD_BRIGHT)
	_clear_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_clear_title)

	_clear_detail = UI.label("", 16, UI.INK)
	_clear_detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_clear_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_clear_detail)

	_clear_items.add_theme_constant_override("separation", 4)
	vbox.add_child(_clear_items)

	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	btns.add_theme_constant_override("separation", 10)
	_next_button = UI.button("下一关", func():
		var nid := Stages.next_stage_id(str(_stage.get("id", "")))
		if not nid.is_empty():
			next_stage_requested.emit(nid), true)
	var btn_replay := UI.button("重玩本关", func(): replay_requested.emit())
	var btn_map := UI.button("返回关卡列表", func(): exit_to_map_requested.emit())
	btns.add_child(_next_button)
	btns.add_child(btn_replay)
	btns.add_child(btn_map)
	vbox.add_child(btns)


func begin_stage(stage: Dictionary) -> void:
	_stage = stage
	_examples_modal.hide()
	_clear_modal.hide()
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


func show_cleared(summary: Dictionary) -> void:
	var passed: bool = bool(summary.get("passed", false))
	_clear_title.text = "✓ 本关通关！" if passed else "牌局结束"
	_clear_title.add_theme_color_override("font_color", Color("#87f2bc") if passed else Color("#ffd28a"))
	var flip_name := DeckBuilder.tile_name(str(summary.get("flip_tile", "")))
	var net := int(summary.get("net_delta", 0))
	var sign_str := "+" if net >= 0 else ""
	_clear_detail.text = "%s　｜　本局净胜：%s%d 分%s" % [
		str(summary.get("title", "")),
		sign_str,
		net,
		"" if flip_name.is_empty() else ("　｜　翻鸡牌：" + flip_name)
	]
	for child in _clear_items.get_children():
		_clear_items.remove_child(child)
		child.queue_free()
	for line in summary.get("items", []):
		var lbl := UI.label("• " + str(line), 14, UI.MUTED)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_clear_items.add_child(lbl)

	var has_next := not Stages.next_stage_id(str(_stage.get("id", ""))).is_empty()
	_next_button.visible = has_next
	_clear_modal.show()


func _open_examples() -> void:
	_examples_modal.show()
