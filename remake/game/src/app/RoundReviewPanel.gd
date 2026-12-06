extends PanelContainer
## 局后大师关键手复盘浮层：展示本局 1–3 手最大期望亏损手牌对比与安顺捉鸡拆解。

const UI := preload("res://src/app/AppTheme.gd")
const TileArt := preload("res://src/presentation/TileArt.gd")
const Catalog := preload("res://src/domain/TileCatalog.gd")

var close_button: Button
var _body: VBoxContainer


func show_mistakes(mistakes: Array, on_close: Callable) -> void:
	add_theme_stylebox_override("panel", UI.elevated_card(Color("#0d2922f6"), 14, 12, Color("#cfa95a"), 2, 12))
	if is_instance_valid(_body):
		remove_child(_body)
		_body.queue_free()
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 10)
	add_child(_body)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	_body.add_child(top)
	var title := UI.label("局后复盘 · 关键几手", 22, Color("#f3d98e"))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	close_button = UI.button("返回结算", on_close, true)
	close_button.custom_minimum_size = Vector2(116, 40)
	top.add_child(close_button)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.scroll_deadzone = 12
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(560, 260)
	_body.add_child(scroll)

	var list := VBoxContainer.new()
	list.mouse_filter = Control.MOUSE_FILTER_PASS
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)

	if mistakes.is_empty():
		var empty_lbl := UI.label("这局打得很稳，没有发现明显失误。", 16, UI.MUTED)
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		list.add_child(empty_lbl)
		return

	for idx in mistakes.size():
		var item: Dictionary = mistakes[idx]
		var card := PanelContainer.new()
		card.mouse_filter = Control.MOUSE_FILTER_PASS
		card.add_theme_stylebox_override("panel", UI.elevated_card(Color("#12362d"), 10, 10, Color("#887040"), 1, 0))
		list.add_child(card)

		var vbox := VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 5)
		card.add_child(vbox)

		var head_row := HBoxContainer.new()
		vbox.add_child(head_row)
		var tag_lbl := UI.label("关键手 #%d · 第 %d 手" % [idx + 1, int(item.turn)], 16, Color("#e6cf8d"))
		tag_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head_row.add_child(tag_lbl)

		var hand_tiles: Array = item.get("hand_tiles", [])
		var chosen_tile := str(item.get("chosen_tile", ""))
		var best_tile := str(item.get("best_tile", ""))
		if not hand_tiles.is_empty():
			var hand_row := HBoxContainer.new()
			hand_row.add_theme_constant_override("separation", 6)
			vbox.add_child(hand_row)
			var hand_tag := UI.label("手牌", 14, UI.MUTED)
			hand_tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			hand_row.add_child(hand_tag)
			var flow := HFlowContainer.new()
			flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			flow.add_theme_constant_override("h_separation", 2)
			flow.add_theme_constant_override("v_separation", 3)
			hand_row.add_child(flow)
			var marked_chosen := false
			var marked_best := false
			for raw_val in hand_tiles:
				var val := str(raw_val)
				var border := Color("#cfbd99")
				var bw := 1
				if not marked_best and val == best_tile and Catalog.valid_value(best_tile):
					border = Color("#f3d98e")
					bw = 2
					marked_best = true
				elif not marked_chosen and val == chosen_tile and Catalog.valid_value(chosen_tile):
					border = Color("#f18c78")
					bw = 2
					marked_chosen = true
				flow.add_child(_tile_card(val, Vector2(26, 35), border, bw))
		else:
			var hand_lbl := UI.label("手牌：%s" % str(item.get("hand_summary", "")), 14, UI.MUTED)
			hand_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			vbox.add_child(hand_lbl)

		var chosen_detail: Dictionary = item.get("chosen_detail", {})
		var best_detail: Dictionary = item.get("best_detail", {})
		var chosen_shanten: int = int(chosen_detail.get("shanten", -99))
		var best_shanten: int = int(best_detail.get("shanten", -99))
		var shanten_gain: int = (chosen_shanten - best_shanten) if (chosen_shanten >= 0 and best_shanten >= 0 and chosen_shanten > best_shanten) else 0
		vbox.add_child(_option_block("你选：" + str(item.get("chosen_label", "")), chosen_tile, Color("#f18c78"), chosen_detail, 0))
		vbox.add_child(_option_block("更建议：" + str(item.get("best_label", "")), best_tile, Color("#f3d98e"), best_detail, shanten_gain))

		var opp_notes: Array = item.get("opponent_notes", [])
		if not opp_notes.is_empty():
			var opp_lines := PackedStringArray()
			for n in opp_notes:
				opp_lines.append(str(n))
			var opp_lbl := UI.label("对手弃牌分析：" + "；".join(opp_lines), 14, Color("#a9d8ea"))
			opp_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			vbox.add_child(opp_lbl)

		var reasons: PackedStringArray = item.get("reasons", PackedStringArray())
		var filtered_reasons := PackedStringArray()
		var has_detail: bool = not str(best_detail.get("status_text", "")).is_empty()
		for r_raw in reasons:
			var r_str: String = str(r_raw)
			if has_detail and (r_str.begins_with("离听牌还差") or r_str.begins_with("再摸 1 张就能听牌") or r_str.begins_with("打完就能听牌") or r_str.begins_with("碰完就能听牌")):
				continue
			filtered_reasons.append(r_str)
		if not filtered_reasons.is_empty():
			var reason_lbl := UI.label("说明：" + "；".join(filtered_reasons), 14, Color("#b8ded0"))
			reason_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			vbox.add_child(reason_lbl)


static func _risk_color(level: String) -> Color:
	match level:
		"high": return Color("#f18c78")
		"medium": return Color("#f0c977")
		"low": return Color("#89f0bd")
	return Color("#c7dfd5")


static func _option_block(title: String, tile: String, accent: Color, detail: Dictionary, shanten_gain: int = 0) -> PanelContainer:
	var box := PanelContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_PASS
	box.add_theme_stylebox_override("panel", UI.card(Color("#0e2b24"), 8, 8, accent * Color(1, 1, 1, 0.55), 1))
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_PASS
	col.add_theme_constant_override("separation", 4)
	box.add_child(col)

	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_PASS
	top.add_theme_constant_override("separation", 8)
	col.add_child(top)
	var lbl := UI.label(title, 15, accent)
	lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(lbl)
	if Catalog.valid_value(tile):
		top.add_child(_tile_card(tile, Vector2(28, 38), accent, 2))
	var status_text: String = str(detail.get("status_text", ""))
	if not status_text.is_empty():
		var st := UI.label(status_text, 14, UI.INK)
		st.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		st.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		st.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		top.add_child(st)
	if shanten_gain > 0:
		var gain_lbl := UI.label("快 %d 步进听" % shanten_gain, 13, Color("#89f0bd"))
		gain_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		top.add_child(gain_lbl)

	var waits: Array = detail.get("wait_tiles", [])
	if not waits.is_empty():
		var w_row := HBoxContainer.new()
		w_row.add_theme_constant_override("separation", 6)
		col.add_child(w_row)
		var shanten: int = int(detail.get("shanten", 1))
		var w_tag := UI.label("听牌" if shanten == 0 else "主要进张", 13, UI.MUTED)
		w_tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		w_row.add_child(w_tag)
		var w_flow := HFlowContainer.new()
		w_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		w_flow.add_theme_constant_override("h_separation", 6)
		w_flow.add_theme_constant_override("v_separation", 4)
		w_row.add_child(w_flow)
		for entry in waits:
			if not (entry is Dictionary):
				continue
			var wt: String = str(entry.get("tile", ""))
			var rem: int = int(entry.get("remaining", 0))
			if not Catalog.valid_value(wt):
				continue
			var cell := HBoxContainer.new()
			cell.add_theme_constant_override("separation", 2)
			cell.add_child(_tile_card(wt, Vector2(22, 30), Color("#cfbd99"), 1))
			var rem_lbl := UI.label("剩%d" % rem, 12, Color("#89f0bd") if rem >= 3 else (Color("#f0c977") if rem > 0 else Color("#f18c78")))
			rem_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			cell.add_child(rem_lbl)
			w_flow.add_child(cell)

	var risk_text: String = str(detail.get("risk_text", ""))
	if not risk_text.is_empty():
		var r_lbl := UI.label("风险：" + risk_text, 13, _risk_color(str(detail.get("risk_level", "medium"))))
		r_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(r_lbl)
	return box


static func _tile_card(value: String, sz: Vector2, border: Color, border_width: int) -> PanelContainer:
	var card := PanelContainer.new()
	card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	card.custom_minimum_size = sz
	card.add_theme_stylebox_override("panel", UI.card(Color("#f4ecd8"), 4, 2, border, border_width))
	var tex := TileArt.face(value)
	if tex != null:
		var icon := TextureRect.new()
		icon.texture = tex
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		card.add_child(icon)
	else:
		var lbl := UI.label(value, 11, Color("#22332a"))
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		card.add_child(lbl)
	return card
