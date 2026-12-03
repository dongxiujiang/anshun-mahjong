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

	# 2. Equivalence + latency benchmark using explicit .bin arg or bundled pro_policy_v2.bin.
	var model_path := ""
	if args.size() >= 1:
		model_path = args[0]
	elif FileAccess.file_exists("res://assets/ai/pro_policy_v2.bin"):
		model_path = "res://assets/ai/pro_policy_v2.bin"
	if not model_path.is_empty() and FileAccess.file_exists(model_path):
		var pol := MasterPolicy.new()
		_check(pol.load_binary(model_path), "loaded binary v2 policy: " + model_path)
		_check(pol.model_version == 2, "model_version == 2")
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
		print("INFERENCE_V2_AVG_MS=", avg_ms)
		_check(avg_ms < 25.0, "v2 inference fast enough headless: %.2f ms" % avg_ms)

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
			var dump := {
				"state": Array(eval_a.state),
				"v_points": eval_a.v_points,
				"candidates": [],
			}
			for r in eval_a.ranked:
				dump.candidates.append({
					"action": r.action,
					"tile_id": r.tile_id,
					"tile": r.tile,
					"features": Array(r.features),
					"logit": r.logit,
					"q_points": r.q_points,
					"p_ready": r.p_ready,
					"p_dealin": r.p_dealin,
					"prob": r.prob,
				})
			var f := FileAccess.open(args[1], FileAccess.WRITE)
			f.store_string(JSON.stringify(dump))
			f.close()

	print("Pro policy: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
