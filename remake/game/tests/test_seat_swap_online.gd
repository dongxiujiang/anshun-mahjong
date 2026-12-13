extends SceneTree

const Client = preload("res://src/network/GameClient.gd")
const Table = preload("res://src/presentation/TableView.gd")
const TableLayout = preload("res://src/presentation/TableLayout.gd")
const TableSettlementFlow = preload("res://src/app/TableSettlementFlow.gd")
const Room = preload("res://src/session/RoomSession.gd")
const MainScene = preload("res://scenes/Main.tscn")

var checks := 0
var failures := 0
var raw_ms := 1000
var nodes: Array = []


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr(message)


func _client(label: String):
	var value := Client.new()
	value.view_changed.connect(func(state):
		if state.has("presentation"):
			value.finish_presentation.call_deferred(state.presentation))
	value.name = label
	root.add_child(value)
	nodes.append(value)
	return value


func _until(predicate: Callable, limit: int = 3000) -> bool:
	for _step in limit:
		raw_ms += 15
		if predicate.call():
			return true
		await process_frame
		OS.delay_msec(1)
	return false


func _test_seat_lighting_symmetry() -> void:
	var table := Table.new(false)
	root.add_child(table)
	nodes.append(table)
	await process_frame
	table.set_viewer(1)
	var base_key_local: Vector3 = TableLayout.facing(1).inverse() * (-table._key_light.basis.z)
	var base_rim_local: Vector3 = TableLayout.facing(1).inverse() * (-table._rim_light.basis.z)
	for seat in [0, 1, 2, 3]:
		table.set_viewer(seat)
		var facing_inv: Basis = TableLayout.facing(seat).inverse()
		var key_local: Vector3 = facing_inv * (-table._key_light.basis.z)
		var rim_local: Vector3 = facing_inv * (-table._rim_light.basis.z)
		check(key_local.is_equal_approx(base_key_local), "key light rotates with viewer seat %d" % seat)
		check(rim_local.is_equal_approx(base_rim_local), "rim light rotates with viewer seat %d" % seat)


func _test_online_multi_round_seat_swap() -> void:
	var server = _client("SeatSwapServer")
	check(server.start_server("654321", 0, {
		"difficulty": "low",
		"ai_delay_ms": 2,
		"presentation_ms": {"dealt": 10, "turn": 5, "response": 5, "ready_draw": 5},
	}, "online"), "online server starts for seat swap test")
	server._host.clock_msec = func(): return raw_ms
	var p1 = _client("HumanOne")
	var p2 = _client("HumanTwo")
	var prof1 := {"player_id": "swap-p1", "nickname": "玩家甲", "room_number": "654321", "mode": "online", "avatar": 1}
	var prof2 := {"player_id": "swap-p2", "nickname": "玩家乙", "room_number": "654321", "mode": "online", "avatar": 2}
	check(p1.connect_room("127.0.0.1", server.local_port, prof1), "human 1 connects")
	check(await _until(func(): return not p1.view.is_empty()), "human 1 receives initial view")
	check(p2.connect_room("127.0.0.1", server.local_port, prof2), "human 2 connects")
	check(await _until(func(): return not p2.view.is_empty()), "human 2 receives initial view")
	if p1.view.is_empty() or p2.view.is_empty():
		return

	# Ready both humans for round 1 and verify seat swap is blocked while rolling.
	check(p1.set_ready(true) and p2.set_ready(true), "both humans ready for round 1")
	check(await _until(func(): return server._host._roll_valid or int(p1.view.room.phase) == Room.Phase.IN_ROUND), "round 1 roll or play begins")
	if server._host._roll_valid:
		var conn1: String = server._peer_connections.values()[0]
		check(not server._host.move_to_empty_seat(conn1, 2), "move_to_empty_seat rejected while dice rolling")

	# Wait for round 1 to enter play, then enable auto_play for both humans to finish round 1 quickly.
	check(await _until(func(): return int(p1.view.room.phase) == Room.Phase.IN_ROUND and int(p1.view.room.round_number) == 1), "round 1 enters IN_ROUND")
	p1.set_auto_play(true)
	p2.set_auto_play(true)
	check(await _until(func(): return int(p1.view.room.phase) == Room.Phase.BETWEEN_ROUNDS and not p1.view.get("settlement", {}).is_empty(), 12000), "round 1 settles cleanly")

	# Swap human 1 to empty seat 2 (or 3) after round 1 settlement.
	var target_seat := 2 if int(p1.view.room.seats[2].ai_id) >= 0 else 3
	check(p1.move_to_empty_seat(target_seat), "human 1 requests seat swap after round 1")
	check(await _until(func(): return int(p1.view.seat) == target_seat), "human 1 view reflects swapped seat")
	check(p1.set_ready(true) and p2.set_ready(true), "both humans ready for round 2 after swap")
	check(await _until(func(): return int(p1.view.room.phase) == Room.Phase.IN_ROUND and int(p1.view.room.round_number) == 2), "round 2 starts after seat swap")
	check(int(p1.view.seat) == target_seat and int(p1.view.round.viewer_seat) == target_seat, "round 2 view uses swapped seat as viewer")

	# Wait until human 1 receives actionable choices in round 2 (turn or response) with presentation released.
	p2.set_auto_play(true)
	var got_choices := await _until(func():
		var acts: Array = p1.view.get("round", {}).get("choices", {}).get("actions", [])
		return not acts.is_empty(), 8000)
	check(got_choices, "swapped human 1 receives non-empty choices in round 2")


func _test_response_buttons_and_hud_restore() -> void:
	var app = MainScene.instantiate()
	root.add_child(app)
	nodes.append(app)
	await process_frame
	await process_frame
	# Simulate play screen after seat swap to seat 3 with pong/kong/pass response choices.
	app._mode = "online"
	app._view = {
		"seat": 3,
		"room": {
			"room_instance_id": "inst-swap",
			"room_number": "654321",
			"round_number": 2,
			"phase": Room.Phase.IN_ROUND,
			"rolling": false,
			"seats": [
				{"player_id": "p0", "nickname": "东", "score": 200, "ai_id": -1, "connected": true, "ready": false, "auto_play": false},
				{"player_id": "", "nickname": "南", "score": 200, "ai_id": 1, "connected": false, "ready": false, "auto_play": false},
				{"player_id": "", "nickname": "西", "score": 200, "ai_id": 2, "connected": false, "ready": false, "auto_play": false},
				{"player_id": "p3", "nickname": "北", "score": 200, "ai_id": -1, "connected": true, "ready": false, "auto_play": false},
			],
		},
		"round": {
			"phase": "response",
			"turn": 0,
			"prompt_id": 7,
			"viewer_seat": 3,
			"dealer": 0,
			"wall_remaining": 40,
			"wall_slots": [],
			"last_discard": {"seat": 0, "tile": "wan5", "tile_id": 12},
			"choices": {"prompt_id": 7, "actions": ["pong", "kong", "pass"], "source": 0, "tile_id": 12, "value": "wan5"},
			"players": [
				{"seat": 0, "hand_count": 13, "hand": [], "draw_id": -1, "has_draw": false, "melds": [], "discards": [], "public_order": [], "ready": false},
				{"seat": 1, "hand_count": 13, "hand": [], "draw_id": -1, "has_draw": false, "melds": [], "discards": [], "public_order": [], "ready": false},
				{"seat": 2, "hand_count": 13, "hand": [], "draw_id": -1, "has_draw": false, "melds": [], "discards": [], "public_order": [], "ready": false},
				{"seat": 3, "hand_count": 13, "hand": [], "draw_id": -1, "has_draw": false, "melds": [], "discards": [], "public_order": [], "ready": false},
			],
		},
		"clock": {"phase": "countdown", "remaining_ms": 15000, "duration_ms": 20000, "kind": "response", "reminder": false},
	}
	app._round_projection = app._view.round.duplicate(true)
	app._clock = app._view.clock.duplicate(true)
	app._show("play")
	# Simulate _hud hidden during flip reveal, then update_screen entering IN_ROUND.
	app._hud.hide()
	TableSettlementFlow.update_screen(app)
	await process_frame
	check(app._hud.visible, "HUD visibility restored when entering IN_ROUND from hidden flip-reveal state")
	check(app._buttons.visible, "pong/kong/pass action strip visible after seat swap")
	check(app._buttons.get_child_count() == 3, "pong/kong/pass renders all 3 action buttons")
	for btn in app._buttons.get_children():
		check(btn.size.x >= 40.0 and btn.size.y >= 40.0, "action button %s has valid clickable size" % btn.action)


func _run() -> void:
	await _test_seat_lighting_symmetry()
	await _test_online_multi_round_seat_swap()
	await _test_response_buttons_and_hud_restore()
	await _finish()


func _finish() -> void:
	for node in nodes:
		if is_instance_valid(node):
			if node.has_method("_reset"):
				node._reset()
			node.queue_free()
	await process_frame
	print("test_seat_swap_online: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
