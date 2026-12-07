extends SceneTree

const Round := preload("res://src/domain/Round.gd")
const Catalog := preload("res://src/domain/TileCatalog.gd")
const ProFeatures := preload("res://src/ai/ProFeatures.gd")
const MasterPolicy := preload("res://src/ai/MasterPolicy.gd")
const ProSearch := preload("res://src/ai/ProSearch.gd")
const AiTeaching := preload("res://src/ai/AiTeaching.gd")
const Ai := preload("res://src/ai/AiPlayer.gd")

var checks := 0
var failures := 0


func _check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		push_error("FAIL: " + msg)


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() == 3:
		_check_zero_init(args[0], args[1], args[2])
		print("Pro zero-init: %d checks, %d failures" % [checks, failures])
		quit(0 if failures == 0 else 1)
		return
	var game := Round.new()
	_check(game.start(0, 2, 3, Catalog.values(987654)), "round started")
	_check(game.begin_dealer_turn(), "dealer turn begun")
	var seat := game.turn
	var view := game.snapshot_for(seat)

	# 1. Feature dims, bounds, and privacy invariance against hidden opponent hands.
	var ext_a := ProFeatures.extract(view)
	_check(ext_a.state.size() == ProFeatures.STATE_DIM, "state size 230")
	_check(not ext_a.candidates.is_empty(), "non-empty candidates")
	for v in ext_a.state:
		_check(is_finite(v) and v >= -1.0 and v <= 1.0, "bounded state value")
	for c in ext_a.candidates:
		_check(c.features.size() == ProFeatures.ACTION_DIM, "candidate action dim 36")
		for v in c.features:
			_check(is_finite(v) and v >= -1.0 and v <= 1.0, "bounded action feature")

	var fake_full := {
		"paused": false,
		"seat": seat,
		"room": {"room_instance_id": "test-pro-room", "round_number": 1, "difficulty": "high"},
		"round": view.duplicate(true),
	}
	for p in fake_full.round.players:
		if p.seat != seat:
			p.hand = [{"id": 99, "value": "wan1"}, {"id": 100, "value": "tong9"}]
	var safe_job := AiTeaching.job_for(fake_full, "pro")
	_check(not safe_job.is_empty(), "job_for valid")
	var ext_b := ProFeatures.extract(safe_job.view)
	_check(ext_a.state == ext_b.state, "privacy state invariance")
	_check(ext_a.candidates.size() == ext_b.candidates.size(), "privacy candidate count")
	for i in ext_a.candidates.size():
		_check(ext_a.candidates[i].features == ext_b.candidates[i].features, "privacy candidate features")

	_check_v3_features(view, ext_a, fake_full)

	# 2. Equivalence + latency benchmark using explicit .bin arg or bundled pro_policy_v2.bin.
	var model_path := ""
	if args.size() >= 1:
		model_path = args[0]
	elif FileAccess.file_exists("res://assets/ai/pro_policy_v2.bin"):
		model_path = "res://assets/ai/pro_policy_v2.bin"
	if not model_path.is_empty() and FileAccess.file_exists(model_path):
		var pol := MasterPolicy.new()
		if not _check_load(pol, model_path):
			quit(1)
			return
		Ai.set_pro_policy_for_test(pol)
		var decision := Ai.decide(view, "pro")
		_check(not decision.is_empty() and decision.action in view.choices.actions, "pro returns legal action")
		var advice := AiTeaching.recommend_one(safe_job.view, "pro")
		_check(advice.get("coach_mode", "") == "pro", "pro teaching uses pro policy")
		Ai.reset_pro_policy_cache()
		var eval_a := pol.evaluate(view)
		var eval_b := pol.evaluate(safe_job.view)
		_check(eval_a.ranked.size() == ext_a.candidates.size(), "ranked size matches candidates")
		_check(is_equal_approx(float(eval_a.v_points), float(eval_b.v_points)), "v_points privacy match")

		var t0 := Time.get_ticks_usec()
		var iters := 20
		for _i in iters:
			pol.evaluate(view)
		var avg_ms := float(Time.get_ticks_usec() - t0) / 1000.0 / float(iters)
		print("INFERENCE_PRO_AVG_MS=", avg_ms)
		_check(avg_ms < 25.0, "pro inference fast enough headless: %.2f ms" % avg_ms)

		# 3. ProSearch 2-ply public-info search determinism, privacy invariance & latency.
		var search_a := ProSearch.decide(view, pol, false)
		var search_b := ProSearch.decide(safe_job.view, pol, false)
		_check(not search_a.is_empty() and search_a.action in view.choices.actions, "ProSearch returns legal action")
		_check(search_a.action == search_b.action and int(search_a.tile_id) == int(search_b.tile_id), "ProSearch privacy invariant")
		var eval_sa := ProSearch.evaluate(view, pol)
		var eval_sb := ProSearch.evaluate(safe_job.view, pol)
		_check(eval_sa.ranked.size() == ext_a.candidates.size(), "ProSearch ranked size matches candidates")
		_check(is_equal_approx(float(eval_sa.ranked[0].q_points), float(eval_sb.ranked[0].q_points)), "ProSearch q_points privacy invariant")

		var ts0 := Time.get_ticks_usec()
		for _i in iters:
			ProSearch.evaluate(view, pol)
		var search_avg_ms := float(Time.get_ticks_usec() - ts0) / 1000.0 / float(iters)
		print("PRO_SEARCH_AVG_MS=", search_avg_ms)
		_check(search_avg_ms < 35.0, "ProSearch fast enough headless: %.2f ms" % search_avg_ms)

		if args.size() >= 2:
			_dump(args[1], _serialize(eval_a))
		elif pol.hidden_dim == 192 and pol.proj_dim == 96 and pol.head_dim == 48:
			_check_zero_init_fixture(model_path, view, pol)

	print("Pro policy: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_load(pol: MasterPolicy, path: String) -> bool:
	var ok := pol.load_binary(path) and pol.model_version in [2, 3]
	_check(ok, "loaded DXMA pro binary: " + path)
	return ok


func _check_v3_features(view: Dictionary, ext_v2: Dictionary, fake_full: Dictionary) -> void:
	var ext := ProFeatures.extract(view, 3)
	var masked := ProFeatures.extract(AiTeaching.job_for(fake_full, "pro").view, 3)
	_check(ext.state == ext_v2.state and ext.state == masked.state, "v3 keeps the state and masks other hands")
	_check(ext.candidates.size() == ext_v2.candidates.size() and ext.candidates.size() == masked.candidates.size(), "v3 keeps candidate enumeration")
	for i in ext.candidates.size():
		var fv: PackedFloat32Array = ext.candidates[i].features
		_check(fv.size() == 44 and fv.slice(0, 36) == ext_v2.candidates[i].features, "v3 keeps the 36 original features")
		_check(fv == masked.candidates[i].features, "v3 produces identical features with opponent hands redacted")
		for j in range(36, 44):
			_check(is_finite(fv[j]) and absf(fv[j]) <= 1.0, "bounded v3 feature")

	var fixture := view.duplicate(true)
	var seat: int = fixture.viewer_seat
	var other: int = (seat + 1) % 4
	fixture.players[seat].hand = []
	var tiles := ["wan1", "wan2", "wan3", "wan9", "tong2", "tong5", "tiao1", "tong8",
		"tiao5", "tiao5", "tiao6", "tiao7", "wan5", "wan5"]
	for i in tiles.size():
		fixture.players[seat].hand.append({"id": i, "value": tiles[i]})
	fixture.choices.actions = ["discard"]
	fixture.choices.discard_ids = range(tiles.size())
	fixture.charge_chickens = {"tong8": {"owner": other}}
	fixture.players[other].ready = true
	fixture.players[other].melds = [{"kind": "pung", "tile": "wan4"}, {"kind": "pung", "tile": "wan6"},
		{"kind": "kong", "tile": "tiao2", "concealed": true, "formed_at": fixture.players[other].discard_count}]
	fixture.players[other].discards = [{"id": 21, "value": "tiao4"}, {"id": 22, "value": "tong3"}]
	var extracted := ProFeatures.extract(fixture, 3)
	var by_tile := {}
	var min_dist := 9
	for c in extracted.candidates:
		by_tile[c.tile] = c.features
		min_dist = mini(min_dist, c.meta.shanten_after)
	_check(by_tile.wan2[36] == 1.0 and by_tile.tiao5[36] == 0.0, "sequence break requires strictly fewer complete runs")
	_check(by_tile.wan9[37] == 1.0 and is_equal_approx(by_tile.tong2[37], 0.8) and is_equal_approx(by_tile.tong5[37], 0.6), "isolated weights by rank")
	_check(by_tile.wan9[38] == 0.0 and by_tile.wan2[38] > 0.0, "neighbor connectivity distinguishes connected tiles")
	_check(by_tile.wan9[42] > by_tile.tong2[42], "flush risk favors the exposed suit")
	_check(by_tile.tong8[43] == 0.0 and by_tile.tiao1[43] != 0.0, "charge EV is limited to live charges")
	var best_outs := []
	var shape_groups := {}
	for c in extracted.candidates:
		var s: int = c.meta.shanten_after
		if not shape_groups.has(s):
			shape_groups[s] = []
		shape_groups[s].append(c.features[41])
		if s == min_dist:
			best_outs.append(c.meta.outs)
	for c in extracted.candidates:
		var s: int = c.meta.shanten_after
		var regressed := s > min_dist
		var relative := -0.5 if regressed else float(c.meta.outs - best_outs.min()) / maxf(1.0, best_outs.max() - best_outs.min())
		_check(c.features[40] == float(regressed) and is_equal_approx(c.features[39], relative), "outs and regression are relative to legal discards")
	for group in shape_groups.values():
		var total := 0.0
		for shape in group:
			total += shape
		_check(absf(total) < 1e-6, "shape scores center on their own shanten group")
	fixture.players[other].melds[2].tile = "tong7"
	fixture.players[other].hand = [{"id": 42, "value": "wan9"}]
	fixture.wall_order = ["tong8", "wan2"]
	var changed := ProFeatures.extract(fixture, 3)
	_check(extracted == changed, "v3 ignores opponent concealed kong value, concealed hand and wall order")
	fixture.players[other].discards.append({"id": 23, "value": "wan9"})
	for c in ProFeatures.extract(fixture, 3).candidates:
		if c.tile == "wan9":
			_check(c.features[42] > 0.0 and c.features[42] < by_tile.wan9[42], "prior discard lowers flush risk without ruling out ron")


func _check_zero_init(v3_path: String, dump_path: String, v2_path: String) -> void:
	var v2 := MasterPolicy.new()
	var v3 := MasterPolicy.new()
	if not _check_load(v2, v2_path) or not _check_load(v3, v3_path):
		return
	_check(v2.model_version == 2 and v3.model_version == 3, "compare DXMA v2 and zero-init v3")
	var positions := []
	for seed in range(987700, 987750):
		var game := Round.new()
		var dealer := seed % 4
		_check(game.start(dealer, 2, 3, Catalog.values(seed)) and game.begin_dealer_turn(), "start real round")
		var target := (seed % 5) * 7
		var last := game.snapshot_for(dealer)
		var turn := 0
		while game.phase != "settled":
			if game.phase == "ready_draw":
				game.finish_draw_animation(game.turn, game.prompt_id)
				continue
			var moved := false
			for seat in 4:
				var choices := game.choices(seat)
				if choices.is_empty():
					continue
				last = game.snapshot_for(seat)
				if turn >= target:
					break
				var pick := Ai.decide(last, "speed")
				moved = game.submit(seat, choices.prompt_id, pick.action, pick.tile_id)
				break
			if not moved:
				break
			turn += 1
		var old := _serialize(v2.evaluate(last))
		var new := _serialize(v3.evaluate(last))
		_check(old.state == new.state and old.candidates.size() == new.candidates.size(), "same real-round state and candidates")
		for i in old.candidates.size():
			var a: Dictionary = old.candidates[i]
			var b: Dictionary = new.candidates[i]
			_check(a.action == b.action and a.tile_id == b.tile_id and a.features == b.features.slice(0, 36), "same candidate and original features")
		positions.append({"seed": seed, "step": turn, "phase": last.phase, "v2": old, "v3": new})
	_dump(dump_path, positions)


func _check_zero_init_fixture(path: String, view: Dictionary, source: MasterPolicy) -> void:
	var data := FileAccess.get_file_as_bytes(path)
	var h := source.hidden_dim
	var u := source.proj_dim
	var start := MasterPolicy.HEADER_BYTES + 4 * (h * source.state_dim + h + 2 * (h * h + h) + h + 1 + u * h)
	var v2 := data.slice(0, start)
	var v3 := v2.duplicate()
	v2.encode_u32(4, 2)
	v2.encode_u32(12, ProFeatures.ACTION_DIM_V2)
	v3.encode_u32(4, 3)
	v3.encode_u32(12, ProFeatures.ACTION_DIM_V3)
	var old_width := 4 * ProFeatures.ACTION_DIM_V2
	var source_width := 4 * source.action_dim
	var zero_columns := PackedByteArray()
	zero_columns.resize(4 * (ProFeatures.ACTION_DIM_V3 - ProFeatures.ACTION_DIM_V2))
	for row in u:
		var offset := start + row * source_width
		var original := data.slice(offset, offset + old_width)
		v2.append_array(original)
		v3.append_array(original)
		v3.append_array(zero_columns)
	var tail := data.slice(start + u * source_width)
	v2.append_array(tail)
	v3.append_array(tail)
	var path2 := "user://pro-fixture-%d-v2.bin" % OS.get_process_id()
	var path3 := "user://pro-fixture-%d-v3.bin" % OS.get_process_id()
	for item in [[path2, v2], [path3, v3]]:
		var f := FileAccess.open(item[0], FileAccess.WRITE)
		f.store_buffer(item[1])
		f.close()
	var old := MasterPolicy.new()
	var expanded := MasterPolicy.new()
	var ok := _check_load(old, path2) and _check_load(expanded, path3)
	DirAccess.remove_absolute(path2)
	DirAccess.remove_absolute(path3)
	if not ok:
		return
	var a := _serialize(old.evaluate(view))
	var b := _serialize(expanded.evaluate(view))
	_check(a.v_points == b.v_points and a.candidates.size() == b.candidates.size(), "zero-init state value and candidate count")
	for i in a.candidates.size():
		for key in ["action", "tile_id", "logit", "q_points", "p_ready", "p_dealin", "prob"]:
			_check(a.candidates[i][key] == b.candidates[i][key], "zero-init preserves " + key)


func _serialize(evaluation: Dictionary) -> Dictionary:
	var dump := {"state": Array(evaluation.state), "v_points": evaluation.v_points, "candidates": []}
	for r in evaluation.ranked:
		dump.candidates.append({
			"action": r.action, "tile_id": r.tile_id, "features": Array(r.features),
			"logit": r.logit, "q_points": r.q_points, "p_ready": r.p_ready,
			"p_dealin": r.p_dealin, "prob": r.prob,
		})
	return dump


func _dump(path: String, value: Variant) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(value, "", true, true))
	f.close()
