extends RefCounted

const GameClient := preload("res://src/network/GameClient.gd")
const MainLobbyBuilder := preload("res://src/app/MainLobbyBuilder.gd")
const Room := preload("res://src/session/RoomSession.gd")
const RoomBrowser := preload("res://src/app/RoomBrowser.gd")
const RECOVERY_RETRY_SECONDS := [1.0, 3.0]


static func configure_directory(app) -> bool:
	app._clear_room_inspector()
	var address: String = app._directory_url.text.strip_edges()
	if address.is_empty():
		app._set_status("请填写在线房间服务地址。")
		return false
	if not is_instance_valid(app._directory) or not app._directory.configure(address):
		app._set_status("在线服务地址无效或暂不可用。")
		return false
	if address != app._settings.profile().directory_url:
		if not app._settings.update({"directory_url": address}):
			app._set_status("服务地址未能保存。")
			return false
	if is_instance_valid(app._voice):
		app._voice.set_directory_url(address)
	return true


static func search_online(app) -> void:
	if app._configure_directory():
		app._set_status("正在读取房间列表…")
		if app._online_rooms.is_empty():
			app._online_count.text = ""
			app._online_results.set_empty_message("正在读取牌桌", "")
		app._directory.list_rooms()


static func create_online(app) -> void:
	if app._configure_directory():
		var profile: Dictionary = app._profile()
		var name: String = app._online_name.text.strip_edges()
		var number: String = app._room_number.text.strip_edges()
		if not number.is_empty() and not app._valid_room_number(number):
			app._set_status("请填写 4–8 位数字房间号。")
			return
		app._set_status("正在创建房间…")
		var settings: Dictionary = app._room_clocks()
		settings.difficulty = profile.difficulty
		settings.seat_difficulties = profile.get("seat_difficulties", [[], [], [], []])
		app._directory.create_room(name if not name.is_empty() else profile.nickname + "麻将局", settings, number)


static func open_join_dialog(app) -> void:
	if not is_instance_valid(app._join_dialog):
		app._join_dialog = MainLobbyBuilder.JoinDialog.new()
		app._join_dialog.theme = MainLobbyBuilder.menu_theme()
		app._join_dialog.background = app._frame
		app._join_dialog.valid_number = app._valid_room_number
		app._join_dialog.submitted.connect(app._find_online)
		app._safe.add_child(app._join_dialog)
		app._fit_modal_shades()
	app._join_dialog.open(app._room_number.text.strip_edges())


static func find_online(app, number: String) -> void:
	if not app._configure_directory():
		return
	if not app._valid_room_number(number):
		app._set_status("请填写 4–8 位数字房间号。")
		return
	app._set_status("正在查找房间…")
	app._directory.find_room(number)


static func refresh_online(app, rooms: Array) -> void:
	if app._screen not in ["home", "connect"] or app._mode != "online" or not is_instance_valid(app._online_results):
		return
	app._online_rooms = rooms.duplicate(true)
	app._online_count.text = "当前开放 %d 桌" % rooms.size()
	app._draw_online_rooms()
	app._set_status("")


static func draw_online_rooms(app) -> void:
	if not is_instance_valid(app._online_results): return
	var filter: String = app._online_filter.text.strip_edges()
	app._online_results.set_rooms(app._online_rooms.filter(func(room):return filter.is_empty() or room.number.contains(filter) or room.name.containsn(filter)))
	if not filter.is_empty() and not app._online_rooms.is_empty():
		app._online_results.set_empty_message("没有匹配的牌桌", "请修改房间号或名称筛选")
	else:
		app._online_results.set_empty_message("暂无开放牌桌", "可以创建房间，或稍后刷新")
	if app._page_key=="online":app._register_page(app._frame,"online")


static func join_online(app, room: Dictionary) -> void:
	if app._screen not in ["home", "connect"] or app._mode != "online" or not app._require_service(): return
	if room.has("owner_token"):
		app._entry_origin = {}
		var own := room.duplicate(true)
		own.requested_seat = 1
		app._join_endpoint(own)
	else: app._inspect_endpoint(room)


static func select_room_seat(app, room: Dictionary, seat: int) -> void:
	if not app._require_service(): return
	app._clear_room_inspector()
	var selection := room.duplicate(true)
	var browser: RoomBrowser = app._online_results
	app._entry_origin = browser.transition_origin(str(room.number)) if is_instance_valid(browser) else {}
	selection.requested_seat = seat
	app._join_endpoint(selection)


static func inspect_endpoint(app, room: Dictionary) -> void:
	if not room.get("host") is String or not room.get("port") is float and not room.get("port") is int: return
	app._clear_room_inspector()
	app._room_inspector = GameClient.new()
	app.add_child(app._room_inspector)
	app._room_inspector.status_changed.connect(app._set_status)
	app._room_inspector.room_inspected.connect(app._show_inspected_room)
	app._room_inspector.inspect_room(room.host,int(room.port))


static func clear_room_inspector(app) -> void:
	if is_instance_valid(app._room_inspector):
		app._room_inspector._reset()
		app._room_inspector.queue_free()
		app._room_inspector = null


static func show_inspected_room(app, room: Dictionary) -> void:
	if app._screen not in ["home", "connect"]: return
	room.room_instance_id = room.get("instance", "")
	if app._mode == "online":
		var rooms: Array = app._online_rooms.duplicate()
		var index := rooms.find_custom(func(row): return row.number == room.number)
		if index >= 0:
			rooms[index] = room
		else:
			rooms.append(room)
		app._online_filter.text = ""
		app._refresh_online(rooms)
		app._online_results.reveal_room(room.number)
	app._set_status("请选择空座；暂离玩家的座位不能加入。")


static func join_endpoint(app, room: Dictionary) -> void:
	var profile: Dictionary = app._profile()
	profile.room_number = room.number
	if room.has("requested_seat"): profile.requested_seat = room.requested_seat
	if room.has("owner_token"): profile.owner_token = room.owner_token
	var ticket: Dictionary = app._settings.remembered_room()
	if ticket.get("mode") != app._mode or ticket.get("room_number") != room.number:
		ticket = {}
	elif room.has("room_instance_id") and room.room_instance_id != ticket.room_instance_id:
		ticket = {}
	elif not room.has("room_instance_id") and (ticket.address != room.host or ticket.port != int(room.port)):
		ticket = {}
	app._restoring = not ticket.is_empty()
	if not app._client.connect_room(room.host, int(room.port), profile, ticket):
		app._restoring = false
		app._set_status("未能连接到该房间。")


static func directory_failed(app, message: String) -> void:
	if app._screen in ["connect","home"] and app._mode == "online":
		if is_instance_valid(app._online_results) and app._status_text == "正在读取房间列表…":
			app._online_count.text = "" if app._online_rooms.is_empty() else "上次刷新 %d 桌" % app._online_rooms.size()
			if app._online_rooms.is_empty():
				app._online_results.set_empty_message("未能读取牌桌", "请检查网络后刷新")
		app._set_status(message)


static func restore_recent_room(app) -> void:
	if app._screen not in ["home","connect"] or not app._view.is_empty() or app._restoring or not app._recovery_ticket.is_empty():
		return
	var ticket: Dictionary = app._settings.remembered_room()
	if ticket.is_empty() or not app._require_service():
		return
	app._mode = "online"
	app._recovery_ticket = ticket
	app._recovery_retries = 0
	app._verify_recent_room()


static func verify_recent_room(app) -> void:
	if app._recovery_ticket.is_empty() or app._application_paused or app._restoring:
		return
	if app._screen not in ["home","connect"] and app._table_recovery != app.TableRecovery.RETRYING:
		return
	var url: String = app._recovery_ticket.get("directory_url", app._settings.profile().directory_url)
	if app._directory.configure(url):
		app._directory.verify_room(app._recovery_ticket.room_number, app._recovery_ticket.room_instance_id)
	else:
		app._recovery_failed("unavailable")


static func recover_online_endpoint(app, room: Dictionary) -> void:
	if app._recovery_ticket.is_empty() or app._application_paused or (app._screen not in ["home","connect"] and app._table_recovery != app.TableRecovery.RETRYING):
		return
	if not app._connect_recovery(app._recovery_ticket, room.host, int(room.port)):
		app._recovery_failed("unavailable")


static func connect_recovery(app, ticket: Dictionary, address: String, port: int) -> bool:
	var profile: Dictionary = app._profile()
	profile.room_number = ticket.room_number
	app._restoring = app._client.connect_room(address, port, profile, ticket)
	if app._restoring and app._table_recovery == app.TableRecovery.RETRYING:
		# A connected socket can still be waiting for its private state and receipt.
		app._recovery_timer.start(GameClient.CONNECT_TIMEOUT_MS / 1000.0)
	return app._restoring


static func recovery_timeout(app) -> void:
	if app._table_recovery == app.TableRecovery.RETRYING and app._restoring:
		app._retry_table()
	else:
		app._verify_recent_room()


static func recovery_failed(app, reason: String) -> void:
	if app._recovery_ticket.is_empty():
		return
	if reason == "missing":
		if app._transition.active:
			app._transition.cancel()
			app._board.modulate.a = 1.0
			app._board_world.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
		app._recovery_ticket.clear()
		app._remember_ticket({})
		app._set_status("")
		if app._table_recovery == app.TableRecovery.RETRYING:
			app._table_recovery = app.TableRecovery.CLOSED
			app._recovery_timer.stop()
			app._sync_foreground_controls()
	elif app._table_recovery == app.TableRecovery.RETRYING or app._recovery_retries < RECOVERY_RETRY_SECONDS.size():
		app._recovery_timer.start(RECOVERY_RETRY_SECONDS[mini(app._recovery_retries, RECOVERY_RETRY_SECONDS.size() - 1)])
		app._recovery_retries += 1
	else:
		app._recovery_ticket.clear()
		app._set_status("暂时无法核对原房间")


static func stop_room_recovery(app, suspend: bool = false) -> void:
	if app._recovery_ticket.is_empty() and (not app._restoring or suspend):
		return
	app._recovery_timer.stop()
	app._directory.cancel()
	if not suspend:
		app._recovery_ticket.clear()
	if app._restoring:
		app._restoring = false
		if suspend and app._table_recovery == app.TableRecovery.RETRYING:
			app._client.cancel_recovery_connection()
		else:
			app._leaving = true
			app._client.leave()
			app._leaving = false
	app._set_status("")


static func remember_ticket(app, ticket: Dictionary) -> void:
	if ticket.get("mode") == "solo":
		return
	if ticket.get("mode") == "online":
		var url: String = app._recovery_ticket.get("directory_url", app._settings.profile().directory_url)
		if not url.is_empty():
			ticket = ticket.duplicate()
			ticket.directory_url = url
			app._voice.set_directory_url(url)
	app._live_ticket = ticket.duplicate(true)
	if not app._settings.remember_room(ticket):
		app._set_status("本机未能保存恢复资料。")


static func retry_table(app) -> void:
	if app._table_recovery != app.TableRecovery.RETRYING or app._application_paused:
		return
	app._stop_room_recovery(true)
	app._verify_recent_room()


static func session_ended(app, reason: String) -> void:
	if app._leaving:
		return
	var restoring: bool = app._restoring
	app._restoring = false
	if app._table_recovery == app.TableRecovery.RETRYING:
		app._recovery_failed("missing" if reason == "room_expired" else "unavailable")
		return
	if app._table_recovery == app.TableRecovery.CLOSED:
		return
	var room: Dictionary = app._view.get("room", {})
	var playing: bool = room.get("rolling", false) or room.get("phase") == Room.Phase.IN_ROUND or app._transition.active
	var same_room: bool = not app._live_ticket.is_empty() and app._live_ticket.room_instance_id == room.get("room_instance_id")
	if playing and same_room and app._mode == "online" and reason in ["disconnected", "room_expired"]:
		app._table_recovery = app.TableRecovery.RETRYING
		app._recovery_ticket = app._live_ticket.duplicate(true)
		app._restoring = false
		app._recovery_retries = 0
		app._dismiss_leave()
		app._cancel_table_input()
		if app._screen != "play": app._show("play")
		app._table_message.text = ""
		app._sync_foreground_controls()
		if reason == "room_expired":
			app._recovery_failed("missing")
		elif not app._application_paused:
			app._verify_recent_room.call_deferred()
		return
	if reason == "room_expired":
		var remembered: Dictionary = app._settings.remembered_room()
		if restoring or (not app._view.is_empty() and app._view.room.room_instance_id == remembered.get("room_instance_id")):
			app._remember_ticket({})
		app._recovery_ticket.clear()
		if restoring:
			app._set_status("")
	elif not app._recovery_ticket.is_empty():
		if reason in ["disconnected", "connection_failed"]:
			app._recovery_failed("unavailable")
		else:
			app._recovery_ticket.clear()
		return
	if app._screen not in ["home", "connect"]:
		app._cancel_flip_reveal()
		app._table.apply_view({})
		app._view.clear()
		app._round_projection.clear()
		app._published_display = []
		app._drag_position = []
		app._action_key = {"reset": true}
		app._clear_tile_action()
		app._show("home")
	if reason == "disconnected" and not restoring:
		app._restore_recent_room.call_deferred()
