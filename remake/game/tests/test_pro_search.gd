extends SceneTree

const Round := preload("res://src/domain/Round.gd")
const Catalog := preload("res://src/domain/TileCatalog.gd")
const Ai := preload("res://src/ai/AiPlayer.gd")
const Search := preload("res://src/ai/ProSearch.gd")
const ProFeatures := preload("res://src/ai/ProFeatures.gd")
const Observation := preload("res://src/ai/AiObservation.gd")

var checks := 0
var failures := 0


func _initialize() -> void:
	var policy := Ai.pro_policy()
	_check(policy != null, "production pro policy is available")
	if policy == null:
		quit(1)
		return

	# Replay the original actions to reach each diagnosed public snapshot.
	_check_replay(880137, 1, 5, 2, 0, 54, [[1, "discard", 11]], ["tiao9", "tong2"], 3, 66)
	_check_replay(880176, 0, 2, 2, 3, 54, [[0, "discard", 22]], ["tiao5", "tiao8", "tong3", "wan3"], 2, 15)
	_check_replay(880054, 2, 6, 5, 1, 50,
		[[2, "discard", 67], [1, "discard", 73], [0, "discard", 8], [1, "pass", 8], [3, "discard", 4], [2, "discard", 66]],
		["wan1", "tong2"], 2, 13)

	_check_charge_guard()
	_check_one_away_sequence_guard()
	_check_response_prior()
	_check_open_risk()
	print("Pro search: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func _check_replay(seed_value: int, dealer: int, red: int, white: int, seat: int, wall: int,
	moves: Array, allowed: Array, dist: int, min_outs: int) -> void:
	var game := Round.new()
	var started := game.start(dealer, red, white, Catalog.values(seed_value)) and game.begin_dealer_turn()
	_check(started, "%d starts" % seed_value)
	if not started:
		return
	for move in moves:
		if not game.submit(move[0], game.prompt_id, move[1], move[2]):
			_check(false, "%d accepts recorded action %s" % [seed_value, move])
			return
	var view := game.snapshot_for(seat)
	_check(view.phase == "turn" and view.turn == seat and view.wall_remaining == wall, "%d reproduces audited turn" % seed_value)
	var ranked: Array = Search.evaluate(view, Ai.pro_policy()).ranked
	var best: Dictionary = ranked[0]
	_check(best.action == "discard" and best.tile in allowed, "%d discards isolated tile, got %s" % [seed_value, best.tile])
	_check(int(best.meta.shanten_after) == dist and int(best.meta.outs) >= min_outs, "%d preserves progress" % seed_value)
	print("Seed %d: %s, shanten %d, outs %d" % [seed_value, best.tile, best.meta.shanten_after, best.meta.outs])


func _check_charge_guard() -> void:
	var hand := ["tiao1", "tiao4", "tiao5", "tiao6", "tong2", "tong3", "tong4", "tong6",
		"tong7", "wan1", "wan2", "wan3", "wan7", "wan7"]
	var ranked := [
		{"action": "discard", "tile": "tiao1", "logit": 28.0, "meta": {"shanten_after": 2, "outs": 20, "live_charge": true}},
		{"action": "discard", "tile": "wan7", "logit": 0.0, "meta": {"shanten_after": 2, "outs": 20, "live_charge": false}},
	]
	var scores := PackedFloat64Array([7.0, 0.0])
	Search._guard_discards(ranked, scores, hand, [], 44)
	_check(scores[0] == 7.0 and scores[1] == 0.0, "a first charge with equal progress and intact sequences keeps its scores")
	ranked[0].meta.outs = 69
	ranked[1].meta.outs = 77
	Search._guard_discards(ranked, scores, hand, [], 44)
	_check(scores[0] == 7.0, "a complete shape with abundant outs can still make a first charge")
	ranked[0].meta.outs = 20
	ranked[1].meta.outs = 26
	Search._guard_discards(ranked, scores, hand, [], 44)
	_check(scores[0] < scores[1], "a first charge that substantially reduces outs falls behind the preserving discard")
	scores[0] = 7.0
	ranked[0].meta.shanten_after = 3
	Search._guard_discards(ranked, scores, hand, [], 44)
	_check(scores[0] < scores[1], "a discard increasing shanten falls behind a legal progress-preserving discard")
	ranked.append({"action": "discard", "tile": "tong3", "logit": 32.0,
		"meta": {"shanten_after": 2, "outs": 20, "live_charge": false}})
	scores = PackedFloat64Array([7.0, 0.0, 8.0])
	Search._guard_discards(ranked, scores, hand, [], 44)
	_check(scores[0] < scores[1] and scores[2] < scores[1],
		"sequence protection cannot make a backwards discard the best choice")


func _check_one_away_sequence_guard() -> void:
	var hand := ["tong2", "tong3", "tong4", "wan6", "wan9", "tiao1", "tiao2", "tiao3",
		"tiao6", "tiao7", "tiao8", "tong7", "tong8", "tong9"]
	var ranked := [
		{"action": "discard", "tile": "tong3", "logit": 28.0, "meta": {"shanten_after": 1, "outs": 8, "live_charge": false}},
		{"action": "discard", "tile": "wan6", "logit": 0.0, "meta": {"shanten_after": 1, "outs": 8, "live_charge": false}},
	]
	var scores := PackedFloat64Array([7.0, 0.0])
	Search._guard_discards(ranked, scores, hand, [], 44)
	_check(scores[0] == 7.0, "one-away guard keeps the neural score with only an isolated middle alternative")
	ranked[1].tile = "wan9"
	Search._guard_discards(ranked, scores, hand, [], 44)
	_check(scores[0] < scores[1], "one-away guard keeps the sequence with an isolated terminal and equal outs")
	ranked[0].p_dealin = 0.04
	ranked[1].p_dealin = 0.17
	scores[0] = 7.0
	Search._guard_discards(ranked, scores, hand, [], 44)
	_check(scores[0] == 7.0, "one-away guard preserves the safer discard when the isolated tile adds substantial risk")


func _check_response_prior() -> void:
	var view := _response_view(["wan1", "wan1", "wan2", "wan3", "wan4", "tong2", "tong3",
		"tong4", "tiao3", "tiao4", "tiao5", "tong7", "tong8"], "wan1")
	var ranked: Array = ProFeatures.extract(view).candidates
	_check(ranked.size() == 2, "fixture offers pong and pass")
	if ranked.size() != 2:
		return
	for i in ranked.size():
		ranked[i].merge({"logit": -40.0 * i, "q_points": 0.0, "candidate_index": i})
	var result: Array = Search.refine(view, {"ranked": ranked}).ranked
	_check(result[0].action == ranked[0].action and result[1].action == ranked[1].action,
		"pong and pass keep their neural ordering")
	_check(is_equal_approx(float(result[0].logit) - float(result[1].logit), 40.0),
		"response keeps its linear logit difference")


func _check_open_risk() -> void:
	var observation := Observation.new(_response_view([], "tong3"))
	var opponent: Dictionary = observation.players[1]
	opponent.melds = [
		{"kind": "pung", "tile": "wan1", "concealed": false},
		{"kind": "kong", "tile": "wan9", "concealed": false, "from_seat": 0},
	]
	var values := {"wan9": 2.0}
	_check(Search._discard_threats(observation, 0, 25, values).is_empty(), "two open melds enter the risk model at wall <= 24")
	var threats := Search._discard_threats(observation, 0, 24, values)
	_check(threats.size() == 1 and float(threats[0].loss) > 22.0, "the open kong and flush route raise the inferred payout")
	var item := {"tile": "wan5"}
	var features := PackedFloat32Array()
	var fresh := Search._threat_risk(item, {"seen_count": 1}, features, threats)
	var seen_three := Search._threat_risk(item, {"seen_count": 3}, features, threats)
	opponent.discards.append("wan5")
	var discarded := Search._threat_risk(item, {"seen_count": 1}, features, threats)
	_check(fresh > seen_three and seen_three > discarded and discarded > 0.0,
		"fresh, three-seen and previously discarded tiles have differentiated risk")
	opponent.melds.append({"kind": "pung", "tile": "wan8", "concealed": false})
	_check(Search._discard_threats(observation, 0, 25, values).size() == 1, "three open melds qualify before the late wall")


func _response_view(hand: Array, tile: String) -> Dictionary:
	var players := []
	for i in 4:
		players.append({"seat": i, "ready": false, "discard_count": 0, "hand": [], "melds": [], "discards": []})
	for i in hand.size():
		players[0].hand.append({"id": i, "value": hand[i]})
	players[1].discards.append({"id": 80, "value": tile})
	players[1].discard_count = 1
	return {"phase": "response", "viewer_seat": 0, "wall_remaining": 34, "chicken_multiplier": 1,
		"draw_kind": "none", "charge_chickens": {}, "players": players,
		"last_discard": {"seat": 1, "tile": tile, "tile_id": 80},
		"response": {"source": 1, "tile": tile, "tile_id": 80},
		"choices": {"prompt_id": 1, "tile_id": 80, "value": tile, "actions": ["pong", "pass"]}}


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("FAIL: " + message)
