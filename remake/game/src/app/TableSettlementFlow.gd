extends RefCounted

const FlipChickenReveal := preload("res://src/app/FlipChickenReveal.gd")
const PlayerBadge := preload("res://src/app/PlayerBadge.gd")
const Room := preload("res://src/session/RoomSession.gd")
const Seats := preload("res://src/domain/Seats.gd")
const SettlementView := preload("res://src/app/SettlementView.gd")
const UI := preload("res://src/app/AppTheme.gd")


static func setup_flip_reveal(app) -> void:
	app._flip_reveal = FlipChickenReveal.new()
	app._safe.add_child(app._flip_reveal)
	app._flip_reveal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	app._flip_reveal.finished.connect(app._flip_reveal_finished)


static func start_flip_reveal(app, key: String, result: Dictionary) -> void:
	if not app._view.get("settlement", {}).is_empty() and is_instance_valid(app._flip_reveal) and app._flip_reveal.present(
		key, result, app._view.room.seats, app._settings.profile().care_mode, app._ui_scale_level):
		app._pending_settlement_key = key
		app._cancel_table_input()
		if is_instance_valid(app._hud):
			app._hud.hide()
		if is_instance_valid(app._ting_overlay):
			app._ting_overlay.clear_all()
		app._sync_foreground_controls()


static func update_screen(app) -> void:
	if app._screen == "settings":
		return
	var room: Dictionary = app._view.room
	var result: Dictionary = app._view.get("settlement", {})
	if room.get("rolling", false) or int(room.phase) == Room.Phase.IN_ROUND:
		app._cancel_flip_reveal()
		if app._screen != "play":
			app._show("play")
		elif is_instance_valid(app._hud) and not app._hud.visible and not app.table_layout_review and not app._transition.active:
			app._hud.show()
			app._fade_in_hud()
		app._refresh_hud()
	elif not result.is_empty():
		var key := "%s/%d" % [room.room_instance_id, int(result.round_number)]
		if app._pending_settlement_key == key and is_instance_valid(app._flip_reveal) and app._flip_reveal.is_active_for(key):
			if app._screen != "play":
				app._show("play")
			if is_instance_valid(app._hud):
				app._hud.hide()
			return
		app._cancel_flip_reveal()
		if app._result_seen != key or app._screen in ["home", "connect"]:
			app._result_seen = key
			app._show("settlement")
		elif app._screen == "room":
			app._refresh_room()
		elif app._screen == "settlement":
			app._refresh_settlement_names()
	elif app._screen != "room":
		app._cancel_flip_reveal()
		app._show("room")
	else:
		app._cancel_flip_reveal()
		app._refresh_room()


static func cancel_flip_reveal(app) -> void:
	app._pending_settlement_key = ""
	if is_instance_valid(app._flip_reveal):
		app._flip_reveal.cancel()


static func flip_reveal_finished(app, key: String) -> void:
	if app._pending_settlement_key == key:
		app._pending_settlement_key = ""
	if not app._view.is_empty():
		app._update_screen()


static func cancel_chicken_reveal(app) -> void:
	if app._chicken_reveal_tween != null and app._chicken_reveal_tween.is_valid():
		app._chicken_reveal_tween.kill()
	app._chicken_reveal_tween = null
	if is_instance_valid(app._table):
		app._table.clear_chicken_highlights()


static func extract_win_badges(result: Dictionary, settlement: Dictionary) -> PackedStringArray:
	var tags: PackedStringArray = PackedStringArray()
	var seen := {}
	var ledger: Dictionary = settlement.get("ledger", {})
	var items_all: Array = ledger.get("items", [])
	for winner in result.get("winners", []):
		var seat := int(winner)
		if seat < 0 or seat >= items_all.size():
			continue
		for entry in items_all[seat]:
			var kind: String = str(entry.get("kind", ""))
			var label: String = str(entry.get("label", ""))
			if kind in ["pattern", "bonus", "win"] and int(entry.get("amount", 0)) > 0:
				if label in ["自摸基础分", "平胡"]:
					continue
				var short_name := SettlementView.score_name(label)
				if not short_name.is_empty() and not seen.has(short_name) and tags.size() < 4:
					seen[short_name] = true
					tags.append(short_name)
	return tags


static func start_chicken_reveal(app, settlement: Dictionary) -> void:
	app._cancel_chicken_reveal()
	if settlement.is_empty() or not is_instance_valid(app._table) or not is_instance_valid(app._fx_stage):
		return
	var ledger: Dictionary = settlement.get("ledger", {})
	var items_all: Array = ledger.get("items", [])
	var hit_ids: Array[int] = []
	var seen_ids := {}
	var counts := {}
	for seat_items in items_all:
		for entry in seat_items:
			var kind: String = str(entry.get("kind", ""))
			if kind not in ["chicken", "charge", "flip"]:
				continue
			var label: String = str(entry.get("label", "鸡牌"))
			var ids: Array = entry.get("tile_ids", [])
			for raw_id in ids:
				var id := int(raw_id)
				if id >= 0 and not seen_ids.has(id) and app._table.tiles.has(id):
					seen_ids[id] = true
					hit_ids.append(id)
					counts[label] = int(counts.get(label, 0)) + 1
	var flip_idx := int(app._round_projection.get("result", {}).get("flip_wall_index", -1))
	if flip_idx >= 0 and not seen_ids.has(flip_idx) and app._table.tiles.has(flip_idx):
		seen_ids[flip_idx] = true
		hit_ids.append(flip_idx)
	if hit_ids.is_empty():
		return
	# 结算静默金光标亮翻出鸡牌与所有计分鸡牌，不再播放连续嘀嘀声与数币噪音
	app._table.set_chicken_highlights(hit_ids)


static func show_win_feedback(app, result: Dictionary, key: String) -> void:
	if app._screen not in ["play","settlement"] or app._view.get("room",{}).is_empty(): return
	if key!=str(app._view.room.room_instance_id)+"/"+str(app._view.room.round_number): return
	var source:=Vector2.ZERO
	var id:int=result.get("win_tile_id",-1)
	if app._table.tiles.has(id):
		var point: Vector2 = app._table.camera.unproject_position(app._table.tiles[id].position)*app._board.size/Vector2(app._board_world.size)
		source=point+app._board.global_position-app._safe.global_position
	var settlement: Dictionary = app._view.get("settlement", {})
	var badges: PackedStringArray = app._extract_win_badges(result, settlement)
	if app._win_feedback.present(key, result, app._view.room.seats, source, badges):
		app._table.pulse_table_shake(0.28)
	app._start_chicken_reveal(settlement)
	app._queue_hud_layout()


static func return_to_settlement(app) -> void:
	var room: Dictionary = app._view.get("room", {})
	if room.is_empty() or room.get("rolling", false) or int(room.phase) == Room.Phase.IN_ROUND or app._view.get("settlement", {}).is_empty():
		return
	app._show("settlement")


static func toggle_settlement_peek(app) -> void:
	if app._screen != "settlement" or app._frame.get_child_count() != 1 or not is_instance_valid(app._peek_return_button):
		return
	app._settlement_peeking = not app._settlement_peeking
	var panel: SettlementView = app._frame.get_child(0)
	panel.set_peeking(app._settlement_peeking)
	if app._settlement_peeking:
		UI.MotionFX.animate_popup_show(app._peek_return_button.get_parent())
		UI.focus_later(app._peek_return_button)
	else:
		UI.MotionFX.animate_popup_hide(app._peek_return_button.get_parent())
		UI.focus_later(panel.peek_button)


static func settlement_viewer(app) -> int:
	var historic := int(app._view.get("settlement", {}).get("viewer_seat", -1))
	return historic if historic in range(4) else int(app._view.seat)


static func refresh_settlement_names(app) -> void:
	app._settlement_names.show_result(app._view.settlement, app._settlement_viewer())
	app._refresh_settlement_ready()
	app._fit_safe_area.call_deferred()


static func refresh_settlement_ready(app) -> void:
	if app._screen != "settlement" or app._frame.get_child_count() != 1:
		return
	var panel := app._frame.get_child(0) as SettlementView
	if is_instance_valid(panel):
		panel.update_ready_state(app._view.get("room", {}), int(app._view.get("seat", -1)), app._mode)


static func fit_settlement(app) -> void:
	if app.table_play_only:
		app._queue_hud_layout()
		return
	if app._frame.get_child_count() == 1:
		var scores: Control = app._frame.get_child(0)
		scores.custom_minimum_size = Vector2(maxf(540, app._safe.size.x * 0.59 - 12), maxf(320, app._safe.size.y - 20))
	if not is_instance_valid(app._settlement_names) or app._screen != "settlement":
		return
	var bounds := Rect2()
	var first := true
	var extent: float = app._table.table_edge() + 0.8
	for x in [-extent, extent]:
		for z in [-extent, extent]:
			var point: Vector2 = app._table.camera.unproject_position(Vector3(x, 0, z)) * app._board.size / Vector2(app._board_world.size)
			point += app._board.global_position - app._settlement_names.global_position
			bounds = Rect2(point, Vector2.ZERO) if first else bounds.expand(point)
			first = false
	for tile in app._table.tiles.values():
		for corner in 8:
			var point: Vector2 = app._table_screen_point(tile.global_transform*tile.get_aabb().get_endpoint(corner))-app._settlement_names.global_position
			bounds=bounds.expand(point)
	app._settlement_names.arrange(bounds)


static func retire_next_round(app) -> void:
	if is_instance_valid(app._next_round_button) and app._next_round_button.get_parent() == app._safe:
		app._safe.remove_child(app._next_round_button); app._next_round_button.queue_free()
	app._next_round_button = null
	if is_instance_valid(app._peek_return_button):
		var holder: Node = app._peek_return_button.get_parent()
		holder.hide()
		holder.queue_free()
	app._peek_return_button = null
	app._settlement_peeking = false


static func position_next_round(_app) -> void:
	# 下一局按钮已固定内置于结算面板底部栏，不再随座位徽章飘动
	return


static func clear_settlement_side_names(app) -> void:
	for index in [1,3]:
		var badge: PlayerBadge = app._settlement_names.badges[index]
		var seat:int=badge.context.get("seat",-1)
		var bounds:=Rect2();var found:=false
		for node in app._table.tiles.values():
			if node.get_meta("zone","")!="hand" or node.get_meta("seat",-1)!=seat:continue
			for corner in 8:
				var point: Vector2 = app._table_screen_point(node.global_transform*node.get_aabb().get_endpoint(corner))
				bounds=bounds.expand(point) if found else Rect2(point,Vector2.ZERO);found=true
		var rect:=badge.get_global_rect()
		if found and rect.intersects(bounds):
			badge.offset_transform_position.y+=maxf(app._safe.global_position.y,bounds.position.y-rect.size.y-6)-rect.position.y


static func settlement_geometry(app) -> Dictionary:
	var polygon:=PackedVector2Array()
	for point in app._table.play_area_polygon():polygon.append(app._table_screen_point(Vector3(point.x,0,point.y)))
	var walls:=[]
	for node in app._table.tiles.values():
		if node.get_meta("zone","")!="wall":continue
		var box:=Rect2()
		for index in 8:
			var point: Vector2 = app._table_screen_point(node.global_transform*node.get_aabb().get_endpoint(index))
			box=Rect2(point,Vector2.ZERO) if index==0 else box.expand(point)
		walls.append(box.grow(4))
	return {"polygon":polygon,"obstacles":walls}


static func constrain_settlement(app) -> void:
	if app._frame.get_child_count() != 1:
		return
	var panel: SettlementView = app._frame.get_child(0)
	var safe_rect: Rect2 = app._safe.get_global_rect()
	if safe_rect.size.x <= 20.0 or safe_rect.size.y <= 20.0:
		return
	# 固定居中位置与统一尺寸，彻底消除每局按剩余牌墙乱跳的问题；同时保证四家亮牌和徽章完全可见
	var min_w: float = panel._body.get_combined_minimum_size().x + panel.get_theme_stylebox("panel").get_minimum_size().x
	var side_margin := maxf(138.0, safe_rect.size.x * 0.14)
	var left_limit := safe_rect.position.x + side_margin
	var right_limit := safe_rect.end.x - side_margin
	var top_limit := safe_rect.position.y + safe_rect.size.y * 0.22
	var bottom_limit := safe_rect.position.y + safe_rect.size.y * 0.76
	var viewer: int = app._settlement_viewer()
	var opposite := Seats.opposite(viewer)
	var left_seat := Seats.previous(viewer)
	var right_seat := Seats.next(viewer)
	var meld_bottom := INF
	var meld_left := -INF
	var meld_right := INF
	for node in app._table.tiles.values():
		var zone: String = node.get_meta("zone", "")
		var seat := int(node.get_meta("seat", -1))
		if zone in ["meld", "chicken"] and seat in [viewer, left_seat, right_seat]:
			for c in 8:
				var point: Vector2 = app._table_screen_point(node.global_transform * node.get_aabb().get_endpoint(c))
				if seat == viewer:
					meld_bottom = minf(meld_bottom, point.y - 6.0)
				elif seat == left_seat:
					meld_left = maxf(meld_left, point.x + 8.0)
				else:
					meld_right = minf(meld_right, point.x - 8.0)
		if zone != "hand":
			continue
		if seat == opposite:
			for c in 8:
				top_limit = maxf(top_limit, app._table_screen_point(node.global_transform * node.get_aabb().get_endpoint(c)).y + 6.0)
		elif seat == viewer:
			for c in 8:
				bottom_limit = minf(bottom_limit, app._table_screen_point(node.global_transform * node.get_aabb().get_endpoint(c)).y - 6.0)
		elif seat == left_seat:
			for c in 8:
				left_limit = maxf(left_limit, app._table_screen_point(node.global_transform * node.get_aabb().get_endpoint(c)).x + 8.0)
		elif seat == right_seat:
			for c in 8:
				right_limit = minf(right_limit, app._table_screen_point(node.global_transform * node.get_aabb().get_endpoint(c)).x - 8.0)
	var soft_bottom := minf(bottom_limit, meld_bottom)
	var soft_left := maxf(left_limit, meld_left)
	var soft_right := minf(right_limit, meld_right)
	if soft_bottom - top_limit >= 220.0 and soft_right - soft_left >= 380.0:
		bottom_limit = soft_bottom
		left_limit = soft_left
		right_limit = soft_right
	var available_w := maxf(320.0, right_limit - left_limit)
	var zoom := UI.scale_factor(app._ui_scale_level)
	var target_w := clampf(safe_rect.size.x * 0.54 * zoom, minf(500.0, available_w), minf(720.0 * zoom, available_w))
	var width := maxf(min_w, target_w)
	var max_h := maxf(180.0, minf(safe_rect.size.y * 0.52, bottom_limit - top_limit - 8.0))
	panel.fit_detail_height(max_h)
	var natural_h := panel.content_height()
	var factor := minf(1.0, minf(available_w / maxf(1.0, width), max_h / maxf(1.0, natural_h)))
	panel.custom_minimum_size = Vector2(width, natural_h)
	panel.size = Vector2(width, natural_h)
	panel.offset_transform_enabled = true
	panel.offset_transform_position = Vector2.ZERO
	panel.offset_transform_scale = Vector2.ONE
	var final_size := Vector2(width, natural_h) * factor
	var center_x := clampf(safe_rect.position.x + safe_rect.size.x * 0.5, left_limit + final_size.x * 0.5, right_limit - final_size.x * 0.5)
	var center_y := clampf((top_limit + bottom_limit) * 0.5, top_limit + final_size.y * 0.5, bottom_limit - final_size.y * 0.5)
	var center := Vector2(center_x, center_y)
	# CenterContainer 始终将其唯一子节点对齐到自身几何中心，直接以 _frame 中心为锚点彻底避免首帧左偏
	var original: Vector2 = app._frame.get_global_rect().get_center()
	panel.offset_transform_pivot_ratio = Vector2(0.5, 0.5)
	panel.offset_transform_scale = Vector2.ONE * factor
	panel.offset_transform_position = (center - original) / app._frame.get_global_transform_with_canvas().get_scale()
	app._settlement_area = Rect2(center - final_size * 0.5, final_size)


static func prepare_next_round(app) -> void:
	if app._view.is_empty():
		return
	var mine := int(app._view.get("seat", -1))
	var mine_ready := mine in range(4) and bool(app._view.room.seats[mine].get("ready", false))
	var target_ready := true if app._mode == "solo" else (not mine_ready)
	if app._mode == "solo" and is_instance_valid(app._next_round_button) and app._next_round_button.disabled:
		return
	if app._client.set_ready(target_ready):
		if app._mode == "solo" and is_instance_valid(app._next_round_button):
			app._next_round_button.disabled = true
			app._next_round_button.text = "开局中…"
		app._refresh_settlement_ready()
	else:
		app._set_status("暂时无法准备下一局。")
