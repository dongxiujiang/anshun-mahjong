extends VBoxContainer
## 新手教学关卡目录与多组合牌型精讲面板（关卡制 + 已通关打勾 + 可重复进入）。

const UI := preload("res://src/app/AppTheme.gd")
const Stages := preload("res://src/tutorial/TutorialStages.gd")
const Progress := preload("res://src/tutorial/TutorialProgress.gd")
const DeckBuilder := preload("res://src/tutorial/TutorialDeckBuilder.gd")
const TileArt := preload("res://src/presentation/TileArt.gd")

signal stage_requested(stage_id: String)
signal closed()

var _progress: Progress
var _body := VBoxContainer.new()
var _summary_label: Label
var _selected_stage_id := ""
var _stage_buttons := {} # stage_id -> Button


func build(progress: Progress, initial_stage_id: String = "") -> void:
	_progress = progress
	_selected_stage_id = initial_stage_id
	add_theme_constant_override("separation", 12)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	add_child(head)
	var title_col := VBoxContainer.new()
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_col.add_theme_constant_override("separation", 2)
	title_col.add_child(UI.label("新手教学 · 安顺捉鸡闯关训练营", 26, UI.GOLD_BRIGHT))
	_summary_label = UI.label("", 15, UI.MUTED)
	title_col.add_child(_summary_label)
	head.add_child(title_col)
	head.add_child(UI.button("返回大厅", func(): closed.emit()))

	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 14)
	add_child(_body)

	refresh()


func refresh() -> void:
	if _progress == null:
		return
	var ids := Stages.stage_ids()
	var cleared := _progress.completed_count(ids)
	_summary_label.text = "已通关：%d / %d 关（全部通关可随时重复进入练习与查看多种组合）" % [cleared, ids.size()]

	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
	_stage_buttons.clear()

	if _selected_stage_id.is_empty():
		_build_map_view()
	else:
		var spec := Stages.get_stage(_selected_stage_id)
		if spec.is_empty():
			_selected_stage_id = ""
			_build_map_view()
		else:
			_build_briefing_view(spec)
	var parent_scroll := get_parent()
	while parent_scroll != null and not (parent_scroll is ScrollContainer):
		parent_scroll = parent_scroll.get_parent()
	if parent_scroll is ScrollContainer:
		parent_scroll.scroll_vertical = 0


func _build_map_view() -> void:
	for chapter in Stages.CHAPTERS:
		var cid: String = str(chapter.id)
		var stages := Stages.stages_in_chapter(cid)
		var ch_done := 0
		for st in stages:
			if _progress.is_completed(str(st.id)):
				ch_done += 1

		var ch_head := HBoxContainer.new()
		ch_head.add_theme_constant_override("separation", 10)
		var ch_title := UI.label("%s（%d / %d）" % [str(chapter.title), ch_done, stages.size()], 20, UI.GOLD)
		ch_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ch_head.add_child(ch_title)
		var ch_sub := UI.label(str(chapter.subtitle), 14, UI.MUTED)
		ch_head.add_child(ch_sub)
		_body.add_child(ch_head)

		var grid := GridContainer.new()
		grid.columns = 2
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_theme_constant_override("h_separation", 10)
		grid.add_theme_constant_override("v_separation", 10)
		_body.add_child(grid)

		for st in stages:
			var sid: String = str(st.id)
			var done := _progress.is_completed(sid)
			var card := PanelContainer.new()
			card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			card.add_theme_stylebox_override("panel", UI.card(
				Color("#1f4536") if done else Color("#122821"),
				12,
				12,
				UI.GOLD_BORDER if done else Color("#355649"),
				2 if done else 1
			))
			var box := VBoxContainer.new()
			box.add_theme_constant_override("separation", 6)
			card.add_child(box)

			var top := HBoxContainer.new()
			top.add_theme_constant_override("separation", 8)
			var num_lbl := UI.label("第 %d 关" % int(st.index), 14, UI.GOLD_BRIGHT if done else UI.GOLD)
			top.add_child(num_lbl)
			var name_lbl := UI.label(str(st.title), 17, UI.INK)
			name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			top.add_child(name_lbl)
			var check_lbl := UI.label(
				"✓ 已通关" if done else "○ 待学习",
				14,
				Color("#7ff0b6") if done else UI.MUTED
			)
			top.add_child(check_lbl)
			box.add_child(top)

			var goal := UI.label(str(st.goal_short), 14, UI.MUTED)
			goal.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			box.add_child(goal)

			var bot := HBoxContainer.new()
			bot.add_theme_constant_override("separation", 8)
			var ex_cnt: int = st.get("examples", []).size()
			var meta_lbl := UI.label("%s · 含 %d 种组合图解" % [str(st.score_tag), ex_cnt], 13, UI.GOLD)
			meta_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			bot.add_child(meta_lbl)

			var open_btn := UI.button("查看与挑战" if not done else "再次练习 ✓", _select_stage.bind(sid), not done)
			open_btn.add_theme_font_size_override("font_size", 14)
			_stage_buttons[sid] = open_btn
			bot.add_child(open_btn)
			box.add_child(bot)

			grid.add_child(card)
	var bottom_spacer := Control.new()
	bottom_spacer.custom_minimum_size = Vector2(0, 14)
	_body.add_child(bottom_spacer)


func _select_stage(stage_id: String) -> void:
	_selected_stage_id = stage_id
	refresh()


func _build_briefing_view(spec: Dictionary) -> void:
	var sid: String = str(spec.id)
	var done := _progress.is_completed(sid)

	var nav := HBoxContainer.new()
	nav.add_theme_constant_override("separation", 10)
	nav.add_child(UI.button("← 返回关卡列表", _select_stage.bind("")))
	var badge := UI.label("✓ 已通关（可随时重玩）" if done else "○ 未通关", 16, Color("#7ff0b6") if done else UI.GOLD)
	badge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nav.add_child(badge)
	var start_btn := UI.button("再次挑战本关" if done else "开始实操闯关", func(): stage_requested.emit(sid), true)
	nav.add_child(start_btn)
	_body.add_child(nav)

	var intro_card := PanelContainer.new()
	intro_card.add_theme_stylebox_override("panel", UI.card(Color("#153128"), 12, 14, UI.GOLD_BORDER, 1))
	var intro_box := VBoxContainer.new()
	intro_box.add_theme_constant_override("separation", 6)
	intro_card.add_child(intro_box)
	intro_box.add_child(UI.label("第 %d 关 · %s　[%s]" % [int(spec.index), str(spec.title), str(spec.score_tag)], 21, UI.GOLD_BRIGHT))
	var rule_lbl := UI.label(str(spec.rule_summary), 15, UI.INK)
	rule_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro_box.add_child(rule_lbl)
	_body.add_child(intro_card)

	var examples: Array = spec.get("examples", [])
	_body.add_child(UI.label("实战常见多种组合图解（共 %d 种）" % examples.size(), 18, UI.GOLD))
	_body.add_child(build_examples_box(examples))


static func build_examples_box(examples: Array) -> VBoxContainer:
	var container := VBoxContainer.new()
	container.add_theme_constant_override("separation", 10)
	container.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	for ex in examples:
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", UI.card(Color("#11261f"), 10, 12, Color("#3a5d4e"), 1))
		var vbox := VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 6)
		card.add_child(vbox)

		vbox.add_child(UI.label(str(ex.get("label", "")), 16, UI.GOLD_BRIGHT))

		var strip := HBoxContainer.new()
		strip.add_theme_constant_override("separation", 10)
		vbox.add_child(strip)

		var melds: Array = ex.get("melds", [])
		if not melds.is_empty():
			var meld_box := HBoxContainer.new()
			meld_box.add_theme_constant_override("separation", 6)
			strip.add_child(meld_box)
			for meld in melds:
				meld_box.add_child(_build_meld_chip(meld))

		var hand: Array = ex.get("hand", [])
		if not hand.is_empty():
			var hand_row := HBoxContainer.new()
			hand_row.add_theme_constant_override("separation", 2)
			for tile_val in hand:
				hand_row.add_child(_tile_thumb(str(tile_val), false, false))
			strip.add_child(hand_row)

		var win_tile: String = str(ex.get("win_tile", ""))
		if not win_tile.is_empty():
			var win_grp := HBoxContainer.new()
			win_grp.add_theme_constant_override("separation", 4)
			var tag := UI.label("胡→", 14, Color("#ffe084"))
			win_grp.add_child(tag)
			win_grp.add_child(_tile_thumb(win_tile, true, false))
			strip.add_child(win_grp)

		var note := UI.label(str(ex.get("note", "")), 14, UI.MUTED)
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vbox.add_child(note)
		container.add_child(card)

	return container


static func _build_meld_chip(meld: Dictionary) -> PanelContainer:
	var kind: String = str(meld.get("kind", "pung"))
	var concealed: bool = bool(meld.get("concealed", false))
	var tile_val: String = str(meld.get("tile", ""))
	var count := 3 if kind == "pung" else 4
	var chip := PanelContainer.new()
	chip.add_theme_stylebox_override("panel", UI.card(Color("#1a382d"), 6, 4, Color("#567c6a"), 1))
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 2)
	chip.add_child(vbox)
	var kind_label := "暗杠" if concealed else ("明/加杠" if kind in ["kong", "add_kong"] else "碰")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 1)
	for i in count:
		row.add_child(_tile_thumb(tile_val, false, concealed and i in [0, 3]))
	vbox.add_child(row)
	var k_lbl := UI.label(kind_label, 11, UI.GOLD)
	k_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(k_lbl)
	return chip


static func _tile_thumb(tile_val: String, highlight_win: bool, face_down: bool) -> PanelContainer:
	var frame := PanelContainer.new()
	var bg := Color("#fff3d4") if highlight_win else (Color("#275b49") if face_down else Color("#f4f0e4"))
	var border := UI.GOLD_BRIGHT if highlight_win else Color("#5e7f6f")
	frame.add_theme_stylebox_override("panel", UI.card(bg, 4, 2, border, 2 if highlight_win else 1))
	var tex := TileArt.face(tile_val)
	if not face_down and tex != null:
		var icon := TextureRect.new()
		icon.texture = tex
		icon.custom_minimum_size = Vector2(26, 36)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame.add_child(icon)
	else:
		var txt := "背" if face_down else DeckBuilder.tile_name(tile_val)
		var lbl := UI.label(txt, 11, Color("#f2e6c8") if face_down else Color("#203229"))
		lbl.custom_minimum_size = Vector2(26, 36)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		frame.add_child(lbl)
	return frame
