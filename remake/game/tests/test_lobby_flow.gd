extends "res://tests/test_play_controls.gd"
const Packs = preload("res://src/audio/VoicePacks.gd")
var _phone: SubViewport

func _run() -> void:
	var folder := "user://lobby-flow-"+str(Time.get_ticks_usec())
	DirAccess.make_dir_absolute(folder)
	var path := folder.path_join("profile.cfg")
	_phone=SubViewport.new();root.add_child(_phone)
	_phone.size=Vector2i(2670,1200)
	_phone.size_2d_override=Vector2i(1602,720)
	_phone.size_2d_override_stretch=true
	_phone.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	app=Main.instantiate();app.table_play_only=true;app._settings=Settings.new(path)
	app._settings.save_profile("预览玩家",1)
	app._settings.update({"directory_url":"http://127.0.0.1:1", "tile_back":"celadon"})
	_phone.add_child(app)
	check(app._screen=="connect" and app._mode=="online" and app._client.ticket.is_empty(),"phone boot opens online lobby without creating or joining a room")
	check(app.table_play_only,"lobby boot retains phone table framing mode")
	for label in ["单机", "创建房间", "加入房间", "刷新房间", "详细设置 ▾"]:
		check(button(label) != null, "empty homepage exposes " + label)
	check(app._online_results.is_visible_in_tree() and button("浏览牌桌") == null, "empty tables share the homepage with the actions")
	check(await until(func(): return app._online_results._empty_title.text == "未能读取牌桌"), "unreachable directory reports a retryable error")
	button("刷新房间").pressed.emit()
	check(app._online_results._empty_title.text == "正在读取牌桌", "manual retry shows a loading state")
	check(await until(func(): return app._online_results._empty_title.text == "未能读取牌桌"), "failed retry keeps the lobby available")
	button("加入房间").pressed.emit()
	app._join_dialog.submit("ab12")
	check(app._join_dialog.opened and app._view.is_empty(), "invalid number leaves the modal open")
	app._go_back()
	check(not app._join_dialog.opened and app._online_results.is_visible_in_tree(), "back dismisses only the join modal")
	app._online_options.set_expanded(true)
	app._go_back()
	check(not app._online_options.expanded and app._online_results.is_visible_in_tree(), "back closes details without hiding the list")
	var authorities := []
	var people := []
	var rows := []
	for index in 2:
		var authority := Client.new();root.add_child(authority);authorities.append(authority)
		authority.start_server(str(1234+index),0,{"room_name":"好友麻将桌"+str(index+1)})
		for person in 2:
			var peer := Client.new();root.add_child(peer);people.append(peer)
			peer.connect_room("127.0.0.1",authority.local_port,{"player_id":"preview-%d-%d"%[index,person],"nickname":"牌友"+str(index*2+person),"room_number":str(1234+index),"avatar":index*4+person+1,"voice_pack":Packs.ORDER[0],"requested_seat":1 if person==0 else 3})
			check(await until(func():return not peer.view.is_empty()),"real lobby occupant joins")
		var room: Dictionary = authority.discovery_info();room.host="127.0.0.1";rows.append(room)
	app._refresh_online(rows)
	check(button("单机") != null and button("刷新房间") != null and app._online_count.text.contains("2"), "occupied tables keep all actions on the same homepage")
	app._online_filter.text = "找不到"
	app._draw_online_rooms()
	check(app._online_results.rooms.is_empty() and app._online_results._empty_title.text == "没有匹配的牌桌", "an empty filter result differs from an empty directory")
	app._show_inspected_room(rows[1])
	check(app._online_results.rooms.size() == 2 and app._online_filter.text.is_empty(), "room-number lookup shows seats without dropping other live tables")
	for i in 16:await process_frame
	var models: Array = app._online_results._world.get_children().map(func(node): return node.get_instance_id())
	check(app.TileArt._tile_back_id == "celadon", "room previews preserve the selected tile colour for the next game")
	var repeated: Array = rows.duplicate(true)
	repeated.reverse()
	app._refresh_online(repeated)
	check(app._online_results._world.get_children().map(func(node): return node.get_instance_id()) == models,
		"an unchanged room listing keeps its rendered tables even when packet order changes")
	var intermediate: Array = rows.duplicate(true)
	intermediate[0].name = "过期更新"
	app._online_results._pressed = true
	app._online_results.set_rooms(intermediate)
	app._online_results.set_rooms(rows)
	app._online_results._pressed = false
	app._online_results._flush_pending()
	check(app._online_results.rooms.all(func(row): return row.name != "过期更新"),
		"the newest packet replaces a queued update even if it returns to the current room state")
	for item in app._online_results._labels:
		check(app._online_results._stage.get_global_rect().grow(2).encloses(item.control.get_global_rect()),"room labels and seat targets remain within their actual stage")
	for width in [1152, 1280, 1602]:
		_phone.size_2d_override = Vector2i(width, 720)
		for frame in 4: await process_frame
		var buttons: Array = app._online_results._labels.filter(func(item): return item.control is Button)
		var visible_seats := true
		for i in buttons.size():
			var rect: Rect2 = buttons[i].control.get_global_rect()
			visible_seats = visible_seats and app._online_results._stage.get_global_rect().grow(2).encloses(rect)
			for j in range(i):
				visible_seats = visible_seats and not rect.intersects(buttons[j].control.get_global_rect())
		check(visible_seats and buttons.size() == 8, "all eight touch targets remain distinct at width " + str(width))
	await _shot("lobby-phone-mode")
	app._open_settings()
	check(is_instance_valid(app._lobby_backdrop) and app._lobby_backdrop.get_child_count()==1,"settings preserves the actual lobby viewport behind its panel")
	app._close_settings()
	app._refresh_online(rows)
	for i in 16:await process_frame
	var room: Dictionary = rows[0]
	var seat_button: Button = button("东家 · 空座", app._online_results)
	check(seat_button != null and not seat_button.disabled, "home offers the requested free seat")
	seat_button.pressed.emit()
	check(await until(func():return not app._view.is_empty() and app._transition.active),"selected seat starts actual descending camera")
	var target: Transform3D = app._table.camera.transform
	check(app._choices().is_empty() and not app._table.is_processing_input(),"entry blocks UI actions without blocking authority")
	if not app._entry_origin.is_empty():
		var index := 0
		for x in [-app._table.table_edge(),app._table.table_edge()]:
			for z in [-app._table.table_edge(),app._table.table_edge()]:
				var actual: Vector2 = app._table.camera.unproject_position(Vector3(x,0,z))*app._board.size/Vector2(app._board_world.size)+app._board.global_position
				check(actual.distance_to(app._entry_origin.corners[index])<35,"entry starts at clicked table: actual=%s expected=%s board=%s source=%s"%[actual,app._entry_origin.corners[index],app._board.get_global_rect(),app._entry_origin.rect])
				index+=1
	for i in 32:await process_frame
	await _shot("entering-phone-mode")
	check(await until(func():return not app._transition.active),"full entry completes")
	check(not app._table.camera.transform.is_equal_approx(target),"camera reaches seated framing")
	check(app._screen=="room" and app._frame.visible,"joined preparation controls return after camera")
	app._start_seating()
	app._transition._process(.25)
	app.propagate_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	app.propagate_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	check(not app._transition.active,"background during entry snaps to final camera instead of restarting")
	app._table.apply_quality("smooth")
	check(not app._table._key_light.shadow_enabled and app._table.camera.environment.reflected_light_source == Environment.REFLECTION_SOURCE_DISABLED,"smooth disables decorative shadows and reflections")
	app._table.apply_quality("detail")
	check(app._table._key_light.shadow_enabled and app._table.camera.environment.reflected_light_source == Environment.REFLECTION_SOURCE_BG,"detail enables shadows and lightweight background reflection")
	await app._back_home()
	check(app._view.is_empty() and not app._transition.active,"real intentional leave completes reverse move and releases its seat")
	check(app._screen=="connect" and app._online_results.is_visible_in_tree() and button("单机") != null,"leaving the room restores the unified homepage")
	app._refresh_online([])
	check(app._online_results._empty_title.text=="暂无开放牌桌" and button("刷新房间") != null,"last room disappearing keeps refresh and empty state on home")
	for peer in people:peer._reset();peer.free()
	for authority in authorities:authority._reset();authority.free()
	await AudioRetirement.release_app(app,self)
	_phone.free()
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(folder)
	print("Lobby flow: %d checks, %d failures"%[checks,failures])
	quit(1 if failures else 0)

func _shot(name: String) -> void:
	var output := OS.get_environment("DONGXIU_LOBBY_CAPTURE")
	if output.is_empty() or DisplayServer.get_name()=="headless":return
	await RenderingServer.frame_post_draw
	if name=="lobby-phone-mode":
		print("LOBBY_VIEWPORT ",app._online_results._viewport.size," stage=",app._online_results._stage.size," camera=",app._online_results._viewport.get_camera_3d()==app._online_results._camera)
	DirAccess.make_dir_recursive_absolute(output)
	var photo:Image = _phone.get_texture().get_image()
	check(photo.get_size()==Vector2i(2670,1200) and app.table_play_only,"capture uses actual phone-mode viewport")
	photo.save_png(output.path_join(name+".png"))
	var manifest := FileAccess.open(output.path_join(name+".json"),FileAccess.WRITE)
	manifest.store_string(JSON.stringify({"kind":"desktop_phone_mode_live_game","viewport":[2670,1200],"logical":[1602,720],"screen":app._screen,"layout_sha256":FileAccess.get_sha256(app._table.LAYOUT_PATH),"real_enet_room_summaries":true,"characters":Packs.ORDER},"\t"))
