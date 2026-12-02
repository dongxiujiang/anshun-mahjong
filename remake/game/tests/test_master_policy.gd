extends SceneTree

const Round := preload("res://src/domain/Round.gd")
const Catalog := preload("res://src/domain/TileCatalog.gd")
const MasterFeatures := preload("res://src/ai/MasterFeatures.gd")
const MasterPolicy := preload("res://src/ai/MasterPolicy.gd")
const AiTeaching := preload("res://src/ai/AiTeaching.gd")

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

	# 1. Privacy invariance: replacing opponents' hands / wall must yield byte-identical extraction.
	var ext_a := MasterFeatures.extract(view)
	_check(ext_a.state.size() == MasterFeatures.STATE_DIM, "state size 148")
	_check(not ext_a.candidates.is_empty(), "non-empty candidates")
	for c in ext_a.candidates:
		_check(c.features.size() == MasterFeatures.ACTION_DIM, "candidate action dim 24")
		for v in c.features:
			_check(is_finite(v) and v >= -1.0 and v <= 1.0, "bounded feature value")

	var fake_full := {
		"paused": false,
		"seat": seat,
		"room": {"room_instance_id": "test-room", "round_number": 1, "difficulty": "high"},
		"round": view.duplicate(true),
	}
	# Inject bogus hidden hands on opponents into full_view, verify job_for + extract stay identical.
	for p in fake_full.round.players:
		if p.seat != seat:
			p.hand = [{"id": 99, "value": "wan1"}, {"id": 100, "value": "tong9"}]
	var safe_job := AiTeaching.job_for(fake_full, "high")
	_check(not safe_job.is_empty(), "job_for valid")
	var ext_b := MasterFeatures.extract(safe_job.view)
	_check(ext_a.state == ext_b.state, "privacy state invariance")
	_check(ext_a.candidates.size() == ext_b.candidates.size(), "privacy candidate count")
	for i in ext_a.candidates.size():
		_check(ext_a.candidates[i].features == ext_b.candidates[i].features, "privacy candidate features")

	# 2. Optional equivalence + latency benchmark using explicit .bin arg or bundled master_policy_v1.bin.
	var model_path := ""
	if args.size() >= 1:
		model_path = args[0]
	elif FileAccess.file_exists("res://assets/ai/master_policy_v1.bin"):
		model_path = "res://assets/ai/master_policy_v1.bin"
	if not model_path.is_empty() and FileAccess.file_exists(model_path):
		var pol := MasterPolicy.new()
		_check(pol.load_binary(model_path), "loaded binary policy: " + model_path)
		var eval_a := pol.evaluate(view)
		var eval_b := pol.evaluate(safe_job.view)
		_check(eval_a.ranked.size() == ext_a.candidates.size(), "ranked size matches candidates")
		_check(is_equal_approx(float(eval_a.v_points), float(eval_b.v_points)), "v_points privacy match")

		var t0 := Time.get_ticks_usec()
		var iters := 20
		for _i in iters:
			pol.evaluate(view)
		var avg_ms := float(Time.get_ticks_usec() - t0) / 1000.0 / float(iters)
		print("INFERENCE_AVG_MS=", avg_ms)
		_check(avg_ms < 25.0, "inference fast enough headless: %.2f ms" % avg_ms)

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

	print("Master policy: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
