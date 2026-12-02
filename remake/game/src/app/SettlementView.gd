extends PanelContainer

const UI := preload("res://src/app/AppTheme.gd")
const MotionConfig := preload("res://src/presentation/MotionConfig.gd")
const Seats := preload("res://src/domain/Seats.gd")
const Catalog := preload("res://src/domain/TileCatalog.gd")
const Tiles := preload("res://src/anshun/scoring/Tiles.gd")
const TileArt := preload("res://src/presentation/TileArt.gd")
const DicePair=preload("res://src/app/DicePairView.gd")
const POSITIONS := ["我", "下", "对", "上"]
const WINDS := ["东", "南", "西", "北"]
const OVERLAY_ROW_SEPARATION := 2
const PAYMENT_COLUMN_WIDTH := 44.0
const SCORE_NAMES := {
	"自摸基础分": "自摸",
	"通行证胡牌": "胡牌",
	"抢杠胡基础分": "抢杠胡",
	"点炮基础分（叫牌）": "杠放炮",
	"点炮基础分（未叫牌）": "杠放炮",
	"报听胡牌": "报听胡",
	"输家报听": "杀报",
	"大干扣": "大干",
	"海底": "海底捞",
	"大对子单吊": "大单吊",
	"荒牌基础补付": "荒牌",
}

var _body: VBoxContainer
var _table_overlay:=false
var next_button: Button
var peek_button: Button
var ready_hint: Label
var _footer: HBoxContainer
var _rows_info:=[]
var _headings:=[]
var _fade_in: Tween


func show_result(settlement: Dictionary, mode: String, return_to_seats: Callable, next_round: Callable, record: Control = null, table_overlay:bool=false, peek_toggle: Callable = Callable(), change_seat: Callable = Callable(), review_callback: Callable = Callable()) -> void:
	_stop_fade()
	if _table_overlay and not table_overlay:
		remove_theme_stylebox_override("panel")
	_table_overlay=table_overlay
	if table_overlay:add_theme_stylebox_override("panel",UI.elevated_card(Color("#0d2922f2"),12,7,Color("#cfa95a"),2,10 if MotionConfig.value("panel", "shadow_enabled") else 0))
	if is_instance_valid(_body):
		remove_child(_body)
		_body.queue_free()
	_body = VBoxContainer.new()
	_rows_info.clear();_headings.clear()
	if table_overlay:_body.add_theme_constant_override("separation",3)
	add_child(_body)
	var ledger: Dictionary = settlement.ledger
	var draw: bool = ledger.winners.is_empty()
	var title := "流局" if draw else "本局结算"
	var flip_tile := str(settlement.get("round_meta", {}).get("flip_tile", ""))
	if draw or not Catalog.valid_value(flip_tile):
		flip_tile = ""
	if table_overlay:
		var heading:=HBoxContainer.new();_body.add_child(heading)
		_headings.append(heading)
		var reason:=HBoxContainer.new();reason.custom_minimum_size.x=100;heading.add_child(reason)
		var red:int=settlement.round_meta.get("die",0);var white:int=settlement.round_meta.get("die_white",0)
		if red in range(1,7) and red==white:
			var pair:=DicePair.new();pair.values=[red,white];reason.add_child(pair)
		elif int(ledger.multiplier)==2:reason.add_child(UI.label("上局流局",16,Color("#e6cf8d")))
		var winner_title:=UI.label(outcome_text(settlement, int(settlement.get("viewer_seat",-1))),21,Color("#f3d98e"))
		winner_title.size_flags_horizontal=Control.SIZE_EXPAND_FILL;winner_title.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER;heading.add_child(winner_title)
		var balance:=HBoxContainer.new();balance.alignment=BoxContainer.ALIGNMENT_END;balance.custom_minimum_size.x=100;heading.add_child(balance)
		if not flip_tile.is_empty():
			_populate_flip_badge(balance, flip_tile, true)
		var header:=HBoxContainer.new();_body.add_child(header)
		_headings.append(header)
		var player:=UI.label("玩家",14,UI.MUTED);player.custom_minimum_size.x=92;header.add_child(player)
		var items:=UI.label("计分项（单家底分）",14,UI.MUTED);items.size_flags_horizontal=Control.SIZE_EXPAND_FILL;header.add_child(items)
		header.add_child(_payment_columns(["上","对","下"],true))
	else:
		var top:=HBoxContainer.new();_body.add_child(top)
		var title_lbl:=UI.label("%s　×%s" % [title, ledger.multiplier], 26)
		title_lbl.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		top.add_child(title_lbl)
		if not flip_tile.is_empty():
			var top_right:=HBoxContainer.new();top_right.alignment=BoxContainer.ALIGNMENT_END;top.add_child(top_right)
			_populate_flip_badge(top_right, flip_tile, false)
	var rows := VBoxContainer.new()
	if table_overlay:rows.add_theme_constant_override("separation",OVERLAY_ROW_SEPARATION)
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if table_overlay:_body.add_child(rows)
	else:
		var scroll:=ScrollContainer.new();scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED;scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL;_body.add_child(scroll);scroll.add_child(rows)
	var viewer := int(settlement.get("viewer_seat", -1))
	var order := [viewer, Seats.previous(viewer), Seats.opposite(viewer), Seats.next(viewer)] if viewer >= 0 else [0, 1, 2, 3]
	for seat in order:
		_add_row(rows, settlement, int(seat), viewer)
	if record != null:
		_body.add_child(record)
		if table_overlay: _headings.append(record)
	var controls := HBoxContainer.new()
	controls.alignment = BoxContainer.ALIGNMENT_END
	controls.add_theme_constant_override("separation", 8)
	_footer = controls
	_body.add_child(controls)
	ready_hint = UI.label("", 13, UI.MUTED)
	ready_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ready_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	controls.add_child(ready_hint)
	peek_button = null
	if table_overlay:
		var leave_btn := UI.button("离开", return_to_seats)
		leave_btn.custom_minimum_size = Vector2(74, 34)
		controls.add_child(leave_btn)
		if peek_toggle.is_valid():
			peek_button = UI.button("查看牌面", peek_toggle)
			peek_button.custom_minimum_size = Vector2(92, 34)
			controls.add_child(peek_button)
	else:
		controls.add_child(UI.button("离开房间", return_to_seats))
	if mode != "solo" and change_seat.is_valid():
		var seat_button := UI.button("换座", change_seat)
		seat_button.custom_minimum_size = Vector2(64, 34) if table_overlay else Vector2(84, 46)
		controls.add_child(seat_button)
	if review_callback.is_valid():
		var review_button := UI.button("大师复盘", review_callback)
		review_button.custom_minimum_size = Vector2(92, 34) if table_overlay else Vector2(114, 46)
		controls.add_child(review_button)
	if mode == "solo":
		next_button = UI.button("下一局", next_round, true)
	else:
		next_button = UI.button("准备下一局", next_round, true)
		next_button.tooltip_text = "所有在线玩家准备后立即开始下一局"
	next_button.custom_minimum_size = Vector2(108, 34) if table_overlay else Vector2(128, 46)
	controls.add_child(next_button)
	if table_overlay:
		_headings.append(controls)
		for child in controls.get_children():
			if child is Button:
				_compact_footer_button(child)
	if is_inside_tree():
		var panel := MotionConfig.section("panel")
		var duration: float = panel.screen_in_duration
		modulate.a = 0.0
		_fade_in = create_tween().set_parallel(true).set_trans(panel.ease_trans).set_ease(Tween.EASE_OUT)
		_fade_in.tween_property(self, "modulate:a", 1.0, duration)
		if MotionConfig.is_detail():
			# The outer transform belongs to the safe-area layout.
			_body.offset_transform_enabled = true
			_body.offset_transform_visual_only = true
			_body.offset_transform_pivot_ratio = Vector2(0.5, 0.5)
			_body.pivot_offset = _body.size / 2.0
			_body.offset_transform_scale = Vector2.ONE * panel.modal_to_scale
			_fade_in.tween_property(_body, "offset_transform_scale", Vector2.ONE, duration).set_trans(panel.modal_in_trans)
		UI.MotionFX.animate_stagger_children(rows.get_children(), floorf(float(panel.card_stagger) * 100.0) / 100.0)


func set_peeking(peek: bool) -> void:
	if _fade_in:
		_fade_in.kill()
	mouse_behavior_recursive = MOUSE_BEHAVIOR_DISABLED if peek else MOUSE_BEHAVIOR_INHERITED
	focus_behavior_recursive = FOCUS_BEHAVIOR_DISABLED if peek else FOCUS_BEHAVIOR_INHERITED
	var panel := MotionConfig.section("panel")
	var duration: float = panel.modal_out_duration
	show()
	_fade_in = create_tween().set_parallel(true).set_trans(panel.ease_trans).set_ease(Tween.EASE_OUT)
	_fade_in.tween_property(self, "modulate:a", 0.0 if peek else 1.0, duration)
	if _body.offset_transform_enabled:
		_fade_in.tween_property(_body, "offset_transform_scale", Vector2.ONE, duration)
		_fade_in.tween_property(_body, "offset_transform_position:y", panel.screen_in_offset_y if peek else 0.0, duration)
	if peek:
		_fade_in.finished.connect(hide)


func _exit_tree() -> void:
	_stop_fade()


func _stop_fade() -> void:
	if _fade_in:
		_fade_in.kill()
		_fade_in = null
	modulate.a = 1.0


func _compact_footer_button(button: Button) -> void:
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		button.remove_theme_stylebox_override(state)
		var style: StyleBox = button.get_theme_stylebox(state).duplicate()
		style.content_margin_top = 2.0
		style.content_margin_bottom = 2.0
		button.add_theme_stylebox_override(state, style)


func _populate_flip_badge(container: HBoxContainer, flip_tile: String, compact: bool) -> void:
	var related: Array = Tiles.flip_related(flip_tile)
	var is_gold := Tiles.is_chicken(flip_tile) or related.any(func(v): return Tiles.is_chicken(str(v)))
	var pill := PanelContainer.new()
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var border := Color("#f2c24e") if is_gold else Color("#b79b58")
	var pad := 2 if compact else 4
	pill.add_theme_stylebox_override("panel", UI.card(Color("#123329ee"), 6, pad, border, 1))
	var related_names := PackedStringArray()
	for v in related:
		related_names.append(tile_name(str(v)))
	pill.tooltip_text = "本局翻鸡：%s（关联：%s）" % [tile_name(flip_tile), " / ".join(related_names)]
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 4 if compact else 6)
	pill.add_child(row)
	var lbl := UI.label("翻鸡", 12 if compact else 14, Color("#ffe394") if is_gold else Color("#dfd0a2"))
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(lbl)
	var face := PanelContainer.new()
	face.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	face.custom_minimum_size = Vector2(20, 26) if compact else Vector2(24, 33)
	face.add_theme_stylebox_override("panel", UI.card(Color("#f4ecd8"), 3, 1, Color("#e8be59") if is_gold else Color("#cfbd99"), 1))
	var texture := TileArt.face(flip_tile)
	if texture != null:
		var icon := TextureRect.new()
		icon.texture = texture
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		face.add_child(icon)
	else:
		face.add_child(UI.label(tile_name(flip_tile), 11, Color("#22332a")))
	row.add_child(face)
	container.add_child(pill)


func update_ready_state(room: Dictionary, viewer_seat: int, mode: String) -> void:
	if not is_instance_valid(next_button) or not is_instance_valid(ready_hint):
		return
	if mode == "solo" or room.is_empty():
		ready_hint.text = ""
		next_button.text = "下一局"
		return
	var seats: Array = room.get("seats", [])
	if seats.size() != 4 or viewer_seat not in range(4):
		return
	var total_humans := 0
	var ready_humans := 0
	var waiting_names := PackedStringArray()
	for seat in 4:
		var m: Dictionary = seats[seat]
		if bool(m.get("connected", false)):
			total_humans += 1
			if bool(m.get("ready", false)):
				ready_humans += 1
			else:
				waiting_names.append("你" if seat == viewer_seat else str(m.get("nickname", "牌友")))
	var mine_ready := bool(seats[viewer_seat].get("ready", false))
	next_button.text = "取消准备" if mine_ready else "准备下一局"
	var variation := &"" if mine_ready else &"PrimaryButton"
	if next_button.theme_type_variation != variation:
		next_button.theme_type_variation = variation
		if _table_overlay:
			_compact_footer_button(next_button)
	if total_humans <= 1:
		ready_hint.text = "点击准备立即开始下一局"
	elif ready_humans >= total_humans:
		ready_hint.text = "全员已准备，即将开局…"
	else:
		ready_hint.text = "已准备 %d/%d · 等待 %s" % [ready_humans, total_humans, "、".join(waiting_names)]


static func outcome_text(settlement: Dictionary, viewer: int) -> String:
	var winners: Array = settlement.ledger.winners
	if winners.is_empty(): return "流局"
	var results := PackedStringArray()
	var players: Array = settlement.get("players", [])
	var meta: Dictionary = settlement.round_meta
	for winner in winners:
		var seat := int(winner)
		var position: String = ["你", "下家", "对家", "上家"][Seats.relative(viewer, seat)] if viewer >= 0 else WINDS[seat] + "家"
		var ready := "（报听）" if players.size() == 4 and players[seat].get("ready", false) else ""
		if meta.get("self_draw", false):
			results.append(position + ready + "自摸")
		else:
			var provider := int(meta.get("discard_seat", -1))
			var source: String = ["你", "下家", "对家", "上家"][Seats.relative(viewer, provider)] if viewer >= 0 and provider in range(4) else (WINDS[provider] + "家" if provider in range(4) else "")
			results.append(position + ready + "胡" + ("（%s）" % source if not source.is_empty() else ""))
	return "、".join(results)

func _add_row(rows: VBoxContainer, settlement: Dictionary, seat: int, viewer: int) -> void:
	var ledger: Dictionary = settlement.ledger
	var occupant: Dictionary = settlement.seats[seat]
	var card := PanelContainer.new()
	var is_winner: bool = ledger.winners.has(seat)
	var row_fill := (Color("#234334") if is_winner else Color("#123028")) if _table_overlay else (Color("#2f493b") if is_winner else Color("#24392f"))
	var row_border := Color("#dfba68") if is_winner else (Color("#587564") if _table_overlay else UI.BORDER)
	card.add_theme_stylebox_override("panel", UI.card(row_fill, 6 if _table_overlay else 9, 2 if _table_overlay else 8, row_border, 2 if is_winner else 1))
	rows.add_child(card)
	var columns := HBoxContainer.new()
	card.add_child(columns)
	var who := VBoxContainer.new()
	if _table_overlay:who.add_theme_constant_override("separation",1)
	who.custom_minimum_size.x = 92 if _table_overlay else 108
	var position: String = POSITIONS[Seats.relative(viewer, seat)] if viewer >= 0 else WINDS[seat]
	var nickname: String = occupant.get("nickname", "")
	if nickname.is_empty():
		nickname = "%s家人机" % WINDS[seat]
	who.add_child(UI.label(("你" if seat==viewer else nickname) if _table_overlay else "%s · %s" % [position, nickname], 14 if _table_overlay else 16,Color("#e6cf8d") if _table_overlay else UI.INK))
	var status: String = "胡牌" if ledger.winners.has(seat) else ledger.status[seat]
	who.add_child(UI.label((position+"　" if _table_overlay and seat!=viewer else "")+status, 12 if _table_overlay else 15, UI.MUTED))
	columns.add_child(who)
	var items := HFlowContainer.new()
	if _table_overlay:items.add_theme_constant_override("h_separation",3);items.add_theme_constant_override("v_separation",2)
	items.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(items)
	var item_rows: Array = ledger.items[seat].duplicate()
	item_rows.sort_custom(func(a, b): return a.opponents.size() > b.opponents.size())
	item_rows=display_items(item_rows)
	for entry in item_rows:
		_add_item(items, entry, seat)
	if item_rows.is_empty():
		items.add_child(UI.label("无计分项", 14 if _table_overlay else 16, UI.MUTED))
	var payments := relative_payments(ledger, seat)
	var score: BoxContainer = _payment_columns(payments,false) if _table_overlay else VBoxContainer.new()
	var delta := int(ledger.deltas[seat])
	if not _table_overlay:
		score.custom_minimum_size.x = 128
		score.add_child(UI.label("%s　累计 %d" % [delta_text(delta), int(settlement.scores[seat])], 17))
	var relative_totals := PackedStringArray()
	for index in 3:
		relative_totals.append("%s%+d" % [["上","对","下"][index], payments[index]])
	if not _table_overlay:score.add_child(UI.label(" ".join(relative_totals),13,UI.MUTED))
	else:score.tooltip_text=" ".join(relative_totals)
	columns.add_child(score)
	_rows_info.append({"card":card,"who":who,"score":score,"items":items,"columns":columns})

static func relative_payments(ledger: Dictionary, owner: int) -> Array:
	return [int(ledger.pairwise[owner][Seats.previous(owner)]), int(ledger.pairwise[owner][Seats.opposite(owner)]), int(ledger.pairwise[owner][Seats.next(owner)])]

func _payment_columns(values: Array, heading: bool) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",2)
	for value in values:
		var color := UI.MUTED if heading or int(value) == 0 else (Color("#7bdda5") if int(value) > 0 else Color("#e1908c"))
		var label := UI.label(str(value) if heading else delta_text(int(value)),14 if heading else 16,color)
		label.custom_minimum_size.x = PAYMENT_COLUMN_WIDTH
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(label)
	return row


static func display_items(items: Array) -> Array:
	var groups:=[];var lookup:={}
	for item in items:
		var opponents:Array=item.opponents.duplicate();opponents.sort()
		var faces: Array = []
		var is_chicken: bool = item.kind in ["chicken","charge","flip"]
		if not is_chicken:
			for value in item.get("tiles", []):
				if not faces.has(value): faces.append(value)
			faces.sort()
		var key:=JSON.stringify([item.kind,item.label,opponents,signf(float(item.amount)),faces,"" if is_chicken else item.get("source",""),item.get("kong_kind",""),item.get("from_seat",-1)])
		if not lookup.has(key):
			lookup[key]=groups.size();groups.append(item.duplicate(true))
		else:
			var group:Dictionary=groups[lookup[key]];group.amount+=item.amount
			group.tiles.append_array(item.get("tiles",[]));group.tile_ids.append_array(item.get("tile_ids",[]))
	return groups

static func score_name(label: String) -> String:
	return SCORE_NAMES.get(label, label)

static func item_caption(item: Dictionary, owner: int) -> String:
	var label := score_name(str(item.get("label", "")))
	if item.get("kind") == "penalty" and not str(item.get("pattern_label", "")).is_empty():
		label = "荒牌" + str(item.pattern_label)
	var provider := int(item.get("from_seat", -1))
	if item.get("kind") == "kong_base":
		if label == "未叫牌杠分": label = "未叫牌" + {"exposed":"明杠","concealed":"暗杠","add_kong":"加杠"}.get(item.get("kong_kind",""),"杠")
		if item.get("kong_kind") == "exposed" and provider in range(4):
			label += "（%s）" % ["你","下家","对家","上家"][Seats.relative(owner,provider)]
	var tiles: Array = item.get("tiles", [])
	var counted: bool = item.get("kind") in ["charge", "chicken"] or (item.get("kind") == "flip" and tiles.all(func(value): return value == tiles[0]))
	var count := "×%d " % tiles.size() if tiles.size() > 1 and counted else ""
	var caption := label + count + delta_text(int(item.amount))
	if item.get("kind") == "kong_base" and provider in range(4) and item.get("kong_kind") != "concealed":
		return caption
	elif item.get("opponents", []).size() < 3:
		var opponents := PackedStringArray()
		for other in item.get("opponents", []):
			opponents.append(["你", "下家", "对家", "上家"][Seats.relative(owner, int(other))])
		caption += "\n计分：" + "／".join(opponents) if not opponents.is_empty() else ""
	return caption

func _add_item(flow: HFlowContainer, item: Dictionary, owner: int) -> void:
	var group: BoxContainer = HBoxContainer.new()
	group.add_theme_constant_override("separation", 3)
	var kind := str(item.get("kind", ""))
	var has_faces: bool = kind in ["chicken","charge","flip","kong_base"] and not item.get("tiles",[]).is_empty()
	if has_faces:
		group.add_child(_item_faces(item, owner))
	var is_pattern := kind == "pattern"
	var details := item_caption(item, owner)
	var label: String = details if not _table_overlay else details.get_slice("\n",0)
	if has_faces:
		label = delta_text(int(item.amount))
	var caption := UI.label(label, 15, Color("#ffe39b") if is_pattern else UI.INK)
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	group.tooltip_text = details
	group.add_child(caption)
	flow.add_child(group)

func _item_faces(item: Dictionary, owner: int) -> BoxContainer:
	var tiles: Array = item.get("tiles", [])
	var exposed: bool = item.get("kind") == "kong_base" and item.get("kong_kind") == "exposed" and tiles.size() == 4
	var relative := Seats.relative(owner, int(item.get("from_seat", -1)))
	var faces: BoxContainer = VBoxContainer.new() if exposed and relative == 2 else HBoxContainer.new()
	faces.alignment = BoxContainer.ALIGNMENT_CENTER
	faces.add_theme_constant_override("separation", 0)
	if exposed and relative == 2:
		var cross := HBoxContainer.new()
		cross.alignment = BoxContainer.ALIGNMENT_CENTER
		faces.add_child(cross)
		cross.add_child(_tile_face(str(tiles[0]), true))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 0)
		faces.add_child(row)
		for index in 3: row.add_child(_tile_face(str(tiles[index]), false))
		return faces
	var is_charge: bool = str(item.get("kind", "")) == "charge"
	for index in tiles.size():
		var cross := is_charge or (exposed and index == (0 if relative == 3 else 3))
		faces.add_child(_tile_face(str(tiles[index]), cross))
	return faces

func _tile_face(value: String, sideways: bool) -> PanelContainer:
	var face := PanelContainer.new()
	face.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	face.set_meta("sideways", sideways)
	face.custom_minimum_size = (Vector2(32, 24) if _table_overlay else Vector2(33, 24)) if sideways else (Vector2(22, 29) if _table_overlay else Vector2(24, 33))
	face.add_theme_stylebox_override("panel", UI.card(Color("#ede6d3"), 3, 2, Color("#cfbd99")))
	var texture := TileArt.face_sideways(value) if sideways else TileArt.face(value)
	if texture != null:
		var icon := TextureRect.new()
		icon.texture = texture
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		face.add_child(icon)
	else: face.add_child(UI.label(tile_name(value), 12, Color("#22332a")))
	return face

func height_for_width(width: float) -> float:
	var style:=get_theme_stylebox("panel")
	var result:float=style.get_minimum_size().y
	for heading in _headings:result+=heading.get_combined_minimum_size().y
	result+=float(_body.get_theme_constant("separation"))*_headings.size()
	for row in _rows_info:
		var available:float=width-style.get_minimum_size().x-row.card.get_theme_stylebox("panel").get_minimum_size().x-row.who.get_combined_minimum_size().x-row.score.get_combined_minimum_size().x-2*row.columns.get_theme_constant("separation")
		var h_sep: int = row.items.get_theme_constant("h_separation")
		var v_sep: int = row.items.get_theme_constant("v_separation")
		var x:=0.0;var line:=0.0;var height:=0.0
		for group in row.items.get_children():
			var extent:Vector2=group.get_combined_minimum_size()
			if x>0 and x+extent.x>available:height+=line+v_sep;x=0;line=0
			x+=extent.x+h_sep;line=maxf(line,extent.y)
		height+=line
		result+=maxf(height,maxf(row.who.get_combined_minimum_size().y,row.score.get_combined_minimum_size().y))+row.card.get_theme_stylebox("panel").get_minimum_size().y
	result+=OVERLAY_ROW_SEPARATION*maxi(0,_rows_info.size()-1)
	return result


static func tile_name(value: String) -> String:
	if not Catalog.valid_value(value):
		return ""
	var suit: String = {"wan": "万", "tiao": "条", "tong": "筒"}[value.left(-1)]
	return value.right(1) + suit


static func delta_text(delta: int) -> String:
	return "+%d" % delta if delta > 0 else str(delta)
