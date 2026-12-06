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
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(560, 260)
	_body.add_child(scroll)

	var list := VBoxContainer.new()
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
		var loss_lbl := UI.label("约少赚 %.1f 分" % float(item.delta_q), 15, Color("#f18c78"))
		head_row.add_child(loss_lbl)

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

		var cmp_row := HBoxContainer.new()
		cmp_row.add_theme_constant_override("separation", 8)
		vbox.add_child(cmp_row)
		var chosen_lbl := UI.label("你选：" + str(item.get("chosen_label", "")), 16, UI.INK)
		chosen_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		cmp_row.add_child(chosen_lbl)
		if Catalog.valid_value(chosen_tile):
			cmp_row.add_child(_tile_card(chosen_tile, Vector2(30, 41), Color("#f18c78"), 2))
		var arrow_lbl := UI.label("▶", 16, Color("#e6cf8d"))
		arrow_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		cmp_row.add_child(arrow_lbl)
		var best_lbl := UI.label("更建议：" + str(item.get("best_label", "")), 16, Color("#ffe394"))
		best_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		cmp_row.add_child(best_lbl)
		if Catalog.valid_value(best_tile):
			cmp_row.add_child(_tile_card(best_tile, Vector2(30, 41), Color("#f3d98e"), 2))

		var reasons: PackedStringArray = item.get("reasons", PackedStringArray())
		if not reasons.is_empty():
			var reason_lbl := UI.label("原因：" + "；".join(reasons), 15, Color("#b8ded0"))
			reason_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			vbox.add_child(reason_lbl)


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
