extends PanelContainer
## 局后大师关键手复盘浮层：展示本局 1–3 手最大期望亏损手牌对比与安顺捉鸡拆解。

const UI := preload("res://src/app/AppTheme.gd")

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
	var title := UI.label("大师局后复盘 · 关键转折", 22, Color("#f3d98e"))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	close_button = UI.button("返回结算", on_close, true)
	close_button.custom_minimum_size = Vector2(116, 40)
	top.add_child(close_button)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(560, 260)
	_body.add_child(scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)

	if mistakes.is_empty():
		var empty_lbl := UI.label("本局节奏稳健，未发现明显期望亏损手。", 16, UI.MUTED)
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		list.add_child(empty_lbl)
		return

	for idx in mistakes.size():
		var item: Dictionary = mistakes[idx]
		var card := PanelContainer.new()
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
		var loss_lbl := UI.label("期望亏损 %.1f 分" % float(item.delta_q), 15, Color("#f18c78"))
		head_row.add_child(loss_lbl)

		var hand_lbl := UI.label("手牌：%s" % str(item.get("hand_summary", "")), 14, UI.MUTED)
		hand_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vbox.add_child(hand_lbl)

		var cmp_text := "你的选择：%s（期望 %.1f）   ▶   大师建议：%s（期望 %.1f，多赚 +%.1f）" % [
			str(item.get("chosen_label", "")),
			float(item.get("chosen_q", 0.0)),
			str(item.get("best_label", "")),
			float(item.get("best_q", 0.0)),
			float(item.get("delta_q", 0.0)),
		]
		var cmp_lbl := UI.label(cmp_text, 15, UI.INK)
		cmp_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vbox.add_child(cmp_lbl)

		var reasons: PackedStringArray = item.get("reasons", PackedStringArray())
		if not reasons.is_empty():
			var reason_lbl := UI.label("解析：" + " ｜ ".join(reasons), 14, Color("#b8ded0"))
			reason_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			vbox.add_child(reason_lbl)
