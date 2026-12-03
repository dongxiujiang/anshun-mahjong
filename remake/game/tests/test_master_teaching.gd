extends SceneTree

const Round := preload("res://src/domain/Round.gd")
const Catalog := preload("res://src/domain/TileCatalog.gd")
const Ai := preload("res://src/ai/AiPlayer.gd")
const Teaching := preload("res://src/ai/AiTeaching.gd")
const MasterPolicy := preload("res://src/ai/MasterPolicy.gd")
const MasterFeatures := preload("res://src/ai/MasterFeatures.gd")

var checks := 0
var failures := 0


func _check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		push_error("FAIL: " + msg)


func _synthetic_policy() -> MasterPolicy:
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
	pol.b_v = PackedFloat32Array([0.1])
	pol.w_g = PackedFloat32Array(); pol.w_g.resize(64)
	pol.w_a = PackedFloat32Array(); pol.w_a.resize(8 * 24)
	pol.b_u = PackedFloat32Array(); pol.b_u.resize(8)
	pol.w_2 = PackedFloat32Array(); pol.w_2.resize(64)
	pol.b_2 = PackedFloat32Array(); pol.b_2.resize(8)
	pol.w_out = PackedFloat32Array(); pol.w_out.resize(32)
	pol.b_out = PackedFloat32Array()
	pol.b_out.resize(4)
	# Make hidden units respond positively to low shanten (slot 14 = gain, slot 15 = outs)
	# and bias b_u[0] = 1.0, w_a[0, 15] = 2.0, w_2[0, 0] = 1.0, w_out[0,0]=1, w_out[1,0]=0.5
	pol.b_u[0] = 0.5
	pol.w_a[15] = 2.0
	pol.w_a[13] = -1.5
	pol.w_2[0] = 1.0
	pol.w_out[0] = 1.0
	pol.w_out[8] = 0.5
	pol.loaded = true
	return pol


func _initialize() -> void:
	var game := Round.new()
	_check(game.start(0, 3, 4, Catalog.values(202612)), "started game")
	_check(game.begin_dealer_turn(), "begun dealer turn")
	var pol := _synthetic_policy()
	Ai.set_master_policy_for_test(pol)

	var full := {
		"paused": false,
		"seat": game.turn,
		"room": {"room_instance_id": "coach-test", "round_number": 1, "difficulty": "high"},
		"round": game.snapshot_for(game.turn),
	}
	var job := Teaching.job_for(full, "high")
	var advice := Teaching.recommend_one(job.view, "high")
	_check(not advice.is_empty(), "advice returned")
	_check(str(advice.get("coach_mode", "")) == "master", "coach_mode == master")
	_check(advice.has("top_choices") and advice.top_choices.size() >= 2, "top_choices populated")
	_check(advice.has("reasons") and not advice.reasons.is_empty(), "reasons populated")
	_check(str(advice.get("coach_summary", "")).length() > str(advice.message).length(), "coach_summary richer than base message")
	var summary_text := str(advice.get("coach_summary", ""))
	for jargon in ["向听", "有效进张", "期望", "｜", "+-"]:
		_check(not summary_text.contains(jargon), "natural coach_summary excludes jargon: " + jargon)
	for reason_line in advice.get("reasons", PackedStringArray()):
		var rs := str(reason_line)
		for jargon in ["向听", "有效进张", "期望", "｜", "+-"]:
			_check(not rs.contains(jargon), "natural reason excludes jargon: " + jargon)
	var neg_gap_summary := Teaching.build_coach_summary(
		"先打5万。",
		[{"action": "discard", "label": "打5万", "q_points": 1.0}, {"action": "discard", "label": "打9筒", "q_points": 2.4}],
		PackedStringArray(["离听牌还差 2 手，有 12 张有用牌能帮上忙"])
	)
	_check(not neg_gap_summary.contains("+-"), "build_coach_summary never prints +- sign bug")

	# Verify privacy: altering hidden opponents hands/tiles cannot alter advice
	var altered := full.duplicate(true)
	for p in altered.round.players:
		if p.seat != game.turn:
			p.hand = [{"id": 99, "value": "tong8"}]
	var job2 := Teaching.job_for(altered, "high")
	var advice2 := Teaching.recommend_one(job2.view, "high")
	_check(advice.action == advice2.action and advice.tile_id == advice2.tile_id, "master teaching invariant to hidden hands")
	_check(str(advice.get("coach_summary", "")) == str(advice2.get("coach_summary", "")), "coach summary privacy invariant")

	Ai.reset_master_policy_cache()
	print("Master teaching: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
