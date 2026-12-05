extends SceneTree

const Round := preload("res://src/domain/Round.gd")
const Catalog := preload("res://src/domain/TileCatalog.gd")
const Ai := preload("res://src/ai/AiPlayer.gd")
const MasterPolicy := preload("res://src/ai/MasterPolicy.gd")
const MasterFeatures := preload("res://src/ai/MasterFeatures.gd")
const RoundCoachTracker := preload("res://src/ai/RoundCoachTracker.gd")
const RoundReviewPanel := preload("res://src/app/RoundReviewPanel.gd")
const SettlementView := preload("res://src/app/SettlementView.gd")

var checks := 0
var failures := 0


func _check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		push_error("FAIL: " + msg)


func _policy_favoring_outs() -> MasterPolicy:
	var pol := MasterPolicy.new()
	pol.state_dim = MasterFeatures.STATE_DIM
	pol.action_dim = MasterFeatures.ACTION_DIM
	pol.hidden_dim = 8
	pol.proj_dim = 8
	pol.head_dim = 8
	pol.w_in = PackedFloat32Array(); pol.w_in.resize(8 * 148)
	pol.b_in = PackedFloat32Array(); pol.b_in.resize(8)
	pol.w_res = PackedFloat32Array(); pol.w_res.resize(64)
	pol.b_res = PackedFloat32Array(); pol.b_res.resize(8)
	pol.w_v = PackedFloat32Array(); pol.w_v.resize(8)
	pol.b_v = PackedFloat32Array([0.0])
	pol.w_g = PackedFloat32Array(); pol.w_g.resize(64)
	pol.w_a = PackedFloat32Array(); pol.w_a.resize(8 * 24)
	pol.b_u = PackedFloat32Array(); pol.b_u.resize(8)
	pol.w_2 = PackedFloat32Array(); pol.w_2.resize(64)
	pol.b_2 = PackedFloat32Array(); pol.b_2.resize(8)
	pol.w_out = PackedFloat32Array(); pol.w_out.resize(32)
	pol.b_out = PackedFloat32Array(); pol.b_out.resize(4)
	# Drive both logit (out0) and q_norm (out1) strongly by shanten_after (13) and outs (15)
	pol.b_u[0] = 0.4
	pol.w_a[13] = -2.0
	pol.w_a[15] = 2.5
	pol.w_2[0] = 1.0
	pol.w_out[0] = 1.5
	pol.w_out[8] = 1.0
	pol.loaded = true
	return pol


func _initialize() -> void:
	var game := Round.new()
	_check(game.start(0, 1, 2, Catalog.values(777)), "round started")
	_check(game.begin_dealer_turn(), "turn begun")

	var pol := _policy_favoring_outs()
	var seat := game.turn
	var full := {
		"paused": false,
		"seat": seat,
		"room": {"room_instance_id": "rev-room", "round_number": 1, "difficulty": "medium"},
		"round": game.snapshot_for(seat),
	}
	var eval := pol.evaluate(full.round)
	var ranked: Array = eval.get("ranked", [])
	_check(ranked.size() >= 2, "ranked candidates >= 2")
	var worst: Dictionary = ranked.back()
	var best: Dictionary = ranked[0]
	_check(float(best.q_points) - float(worst.q_points) > 0.1, "worst has strictly lower q than best")

	var tracker := RoundCoachTracker.new()
	_check(tracker.record_submission(full, str(worst.action), int(worst.tile_id)), "recorded human submission")
	var mistakes := tracker.analyze_round(pol, 3, 0.01)
	_check(mistakes.size() == 1, "detected 1 mistake")
	_check(str(mistakes[0].best_tile) == str(best.tile), "best_tile matches master pick")
	_check(str(mistakes[0].chosen_tile) == str(worst.tile), "chosen_tile matches worst pick")
	_check(not mistakes[0].reasons.is_empty(), "reasons populated")

	# UI lifecycle smoke check on RoundReviewPanel and SettlementView optional callback
	var cb_state := {"closed": false, "opened": false}
	var panel := RoundReviewPanel.new()
	root.add_child(panel)
	panel.show_mistakes(mistakes, func(): cb_state.closed = true)
	_check(is_instance_valid(panel.close_button), "review close button built")
	panel.close_button.pressed.emit()
	_check(cb_state.closed, "close callback invoked")
	panel.free()

	var sv := SettlementView.new()
	root.add_child(sv)
	var fake_settlement := {
		"round_number": 1,
		"viewer_seat": 0,
		"round_meta": {"die": 2, "die_white": 3, "flip_tile": "wan5", "self_draw": true},
		"scores": [212, 196, 196, 196],
		"players": [
			{"seat": 0, "ready": false},
			{"seat": 1, "ready": false},
			{"seat": 2, "ready": false},
			{"seat": 3, "ready": false},
		],
		"seats": [
			{"seat": 0, "nickname": "A", "avatar": 1},
			{"seat": 1, "nickname": "B", "avatar": 1},
			{"seat": 2, "nickname": "C", "avatar": 1},
			{"seat": 3, "nickname": "D", "avatar": 1},
		],
		"ledger": {
			"multiplier": 1,
			"winners": [0],
			"status": ["胡牌", "叫牌", "未叫", "未叫"],
			"deltas": [12, -4, -4, -4],
			"pairwise": [[0, 4, 4, 4], [-4, 0, 0, 0], [-4, 0, 0, 0], [-4, 0, 0, 0]],
			"items": [[], [], [], []],
		},
	}
	var noop := func(): pass
	var record := Label.new()
	record.text = "record submission"
	sv.show_result(fake_settlement, "online", noop, noop, record, true, Callable(), Callable(), func(): cb_state.opened = true)
	await process_frame
	_check(record.is_visible_in_tree() and record.get_parent() == sv._body, "record submission is visible outside the score table")
	sv.update_ready_state({"seats": [{"connected": true, "ready": true, "nickname": "A"}, {"connected": true, "ready": false, "nickname": "B"}, {"connected": true, "ready": false, "nickname": "C"}, {"connected": true, "ready": true, "nickname": "D"}]}, 0, "online")
	_check(sv.ready_hint.visible and sv.ready_hint.text.contains("B") and sv.ready_hint.text.contains("C"), "waiting player names appear directly in the ready hint")
	await process_frame
	var rev_btn: Button = null
	for c in sv._footer.find_children("*", "Button", true, false):
		if c is Button and c.text == "大师复盘":
			rev_btn = c
	_check(rev_btn != null and rev_btn.is_visible_in_tree(), "settlement footer includes the review button")
	if rev_btn != null:
		rev_btn.pressed.emit()
	_check(cb_state.opened, "review callback invoked from settlement footer")
	sv.free()

	print("Round review: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
