extends Node
## 教学关卡实时控制器：驱动权威 Round 与 ScoringEngine，按引导步骤限制/提示玩家操作，演练陪练对手并生成通关结算明细。

const Round := preload("res://src/domain/Round.gd")
const Scoring := preload("res://src/anshun/scoring/ScoringEngine.gd")
const RulesConfig := preload("res://src/anshun/scoring/RulesConfig.gd")
const Room := preload("res://src/session/RoomSession.gd")
const Protocol := preload("res://src/domain/Protocol.gd")
const DeckBuilder := preload("res://src/tutorial/TutorialDeckBuilder.gd")
const RuleEngine := preload("res://src/anshun/scoring/RuleEngine.gd")

signal view_changed(view: Dictionary)
signal step_changed(info: Dictionary)
signal guidance_toast(message: String)
signal stage_cleared(summary: Dictionary)

var stage: Dictionary = {}
var step_delay_s := 0.36
var _round: Round
var _profile: Dictionary = {}
var _step_idx := 0
var _opp_idx := 0
var _actions_taken: Array[String] = []
var _settled_emitted := false
var _timer: Timer
var _room_instance := ""


func _ready() -> void:
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.timeout.connect(_advance_step)
	add_child(_timer)


func stop() -> void:
	if is_instance_valid(_timer):
		_timer.stop()
	_round = null
	stage = {}
	_step_idx = 0
	_opp_idx = 0
	_actions_taken.clear()
	_settled_emitted = false


func start(stage_spec: Dictionary, profile: Dictionary = {}) -> bool:
	stop()
	if stage_spec.is_empty():
		return false
	stage = stage_spec.duplicate(true)
	_profile = profile.duplicate(true)
	_room_instance = "tutorial-" + str(stage.get("id", "stage"))

	var dealer: int = int(stage.get("dealer", 0))
	var red: int = int(stage.get("red", 1))
	var white: int = int(stage.get("white", 2))
	var deck := DeckBuilder.build_deck(
		dealer,
		red,
		stage.get("seat_hands", [[], [], [], []]),
		stage.get("head_draws", []),
		stage.get("tail_draws", [])
	)
	if deck.is_empty():
		return false

	_round = Round.new()
	if not _round.start(dealer, red, white, deck):
		return false
	if not _round.begin_dealer_turn():
		return false

	var setup_moves: Array = stage.get("setup_moves", [])
	if not _run_setup_moves(setup_moves):
		return false

	# If opponents need to move immediately before Seat 0's first prompt, advance them.
	if step_delay_s <= 0.0:
		_advance_until_player_or_settled(true)
		_emit_state()
	else:
		_advance_unscripted_ready_and_pass()
		_emit_state()
		_schedule_if_needed()
	return true


func submit_player(prompt_id: int, action: String, tile_id: int = -1) -> bool:
	if _round == null or _round.phase == "settled":
		return false
	if prompt_id != int(_round.prompt_id):
		return false
	var legal := _round.choices(0)
	if legal.is_empty():
		return false

	var steps: Array = stage.get("player_steps", [])
	if _step_idx < steps.size():
		var step: Dictionary = steps[_step_idx]
		var allowed_actions: Array = step.get("allowed_actions", [])
		if not allowed_actions.is_empty() and action not in allowed_actions:
			guidance_toast.emit(str(step.get("wrong_hint", "请按上方提示操作。")))
			return false
		var allowed_tiles: Array = step.get("allowed_tiles", [])
		if not allowed_tiles.is_empty():
			var val: String = _tile_value_for_action(legal, tile_id)
			if val not in allowed_tiles:
				guidance_toast.emit(str(step.get("wrong_hint", "请按提示选择高亮的目标牌。")))
				return false

	if not _round.submit(0, prompt_id, action, tile_id):
		return false

	_actions_taken.append(action)
	_step_idx += 1

	if step_delay_s <= 0.0:
		_advance_until_player_or_settled(false)
		_emit_state()
	else:
		_emit_state()
		_schedule_if_needed()
	return true


func notify_ready_draw_animation_done(expected_prompt: int) -> bool:
	if _round == null:
		return false
	if _round.phase == "ready_draw" and _round.turn == 0 and expected_prompt == int(_round.prompt_id):
		if _round.finish_draw_animation(0, expected_prompt):
			_emit_state()
			_schedule_if_needed()
			return true
	return false


func current_step_info() -> Dictionary:
	var steps: Array = stage.get("player_steps", [])
	var total: int = steps.size()
	var idx: int = mini(_step_idx, maxi(0, total - 1))
	var step: Dictionary = steps[idx] if idx < total else {}
	var legal: Dictionary = _round.choices(0) if _round != null else {}
	var waiting_player: bool = not legal.is_empty() and (_round == null or _round.phase != "settled")

	var hint_ids: Array[int] = []
	var hint_tile_values: Array = step.get("hint_tiles", []) if waiting_player else []
	if _round != null and waiting_player and not hint_tile_values.is_empty():
		var search_ids: Array = []
		if legal.get("actions", []).has("discard"):
			search_ids = legal.get("discard_ids", [])
		elif legal.get("actions", []).has("ready"):
			search_ids = legal.get("ready_ids", [])
		for id in search_ids:
			var tid := int(id)
			if _round.wall.value(tid) in hint_tile_values:
				hint_ids.append(tid)

	return {
		"stage_id": str(stage.get("id", "")),
		"step_index": mini(_step_idx + 1, maxi(1, total)),
		"total_steps": maxi(1, total),
		"waiting_player": waiting_player,
		"prompt": str(step.get("prompt", "请等待对手行牌…")) if waiting_player else "对手正在行牌…",
		"allowed_actions": step.get("allowed_actions", []),
		"hint_ids": hint_ids,
	}


func _tile_value_for_action(legal: Dictionary, tile_id: int) -> String:
	if _round == null:
		return ""
	if tile_id >= 0:
		return _round.wall.value(tile_id)
	return str(legal.get("value", ""))


func _run_setup_moves(moves: Array) -> bool:
	var guard := 0
	for mv in moves:
		var target_seat: int = int(mv.get("seat", 0))
		var action: String = str(mv.get("action", "discard"))
		var target_tile: String = str(mv.get("tile", ""))
		var executed := false
		while guard < 120:
			guard += 1
			if _round.phase == "settled":
				return false
			if _round.phase == "ready_draw":
				_round.finish_draw_animation(_round.turn, _round.prompt_id)
				continue
			# Clear any unintended response seat before target_seat acts
			var progressed := false
			for s in 4:
				var ch := _round.choices(s)
				if ch.is_empty():
					continue
				if s == target_seat and ch.get("actions", []).has(action):
					var tid := _find_tile_id(s, ch, action, target_tile)
					if not _round.submit(s, int(ch.prompt_id), action, tid):
						return false
					executed = true
					progressed = true
					break
				elif _round.phase == "response":
					if not _round.submit(s, int(ch.prompt_id), "pass", int(ch.get("tile_id", -1))):
						return false
					progressed = true
					break
				else:
					# Unscripted turn discard shouldn't happen in setup, bail out if mismatch
					return false
			if executed:
				break
			if not progressed:
				return false
		if not executed:
			return false
	return true


func _advance_step() -> void:
	if _round == null:
		return
	if _step_once():
		_emit_state()
		_schedule_if_needed()


func _advance_until_player_or_settled(initial: bool) -> void:
	var guard := 0
	while guard < 120 and _round != null and _round.phase != "settled":
		guard += 1
		if not _round.choices(0).is_empty():
			break
		if not _step_once():
			break
		if initial and not _round.choices(0).is_empty():
			break


func _advance_unscripted_ready_and_pass() -> void:
	if _round == null or _round.phase == "settled":
		return
	if _round.phase == "ready_draw" and _round.turn != 0:
		_round.finish_draw_animation(_round.turn, _round.prompt_id)


func _step_once() -> bool:
	if _round == null or _round.phase == "settled":
		return false
	if _round.phase == "ready_draw":
		return _round.finish_draw_animation(_round.turn, _round.prompt_id)

	# Handle any opponent response before seat 0 or opponent turns
	for s in range(1, 4):
		var ch := _round.choices(s)
		if ch.is_empty():
			continue
		var scripted := _match_opponent_script(s, ch)
		if not scripted.is_empty():
			var act: String = str(scripted.action)
			var tid := _find_tile_id(s, ch, act, str(scripted.get("tile", "")))
			if _round.submit(s, int(ch.prompt_id), act, tid):
				_opp_idx += 1
				return true
			return false
		if _round.phase == "response":
			return _round.submit(s, int(ch.prompt_id), "pass", int(ch.get("tile_id", -1)))
		var did: int = int(_round.players[s].draw_id)
		var d_ids: Array = ch.get("discard_ids", [])
		var chosen_id: int = did if d_ids.has(did) else int(d_ids[0])
		return _round.submit(s, int(ch.prompt_id), "discard", chosen_id)
	return false


func _match_opponent_script(seat: int, ch: Dictionary) -> Dictionary:
	var opp_list: Array = stage.get("opponent_script", [])
	if _opp_idx >= opp_list.size():
		return {}
	var cand: Dictionary = opp_list[_opp_idx]
	if int(cand.get("seat", -1)) != seat:
		return {}
	if str(cand.get("phase", _round.phase)) != str(_round.phase):
		return {}
	if not ch.get("actions", []).has(str(cand.get("action", ""))):
		return {}
	return cand


func _find_tile_id(seat: int, legal: Dictionary, action: String, tile_val: String) -> int:
	if action in ["pass", "win", "self_win"]:
		return int(legal.get("tile_id", -1)) if action in ["pass", "win"] else -1
	if action in ["pong", "kong"]:
		return int(legal.get("tile_id", -1))
	var pool: Array = legal.get(action + "_ids", [])
	if tile_val.is_empty():
		return int(pool[0]) if not pool.is_empty() else -1
	for id in pool:
		var tid := int(id)
		if _round.wall.value(tid) == tile_val:
			return tid
	# Fallback to player's hand for turn discard if pool matched differently
	for id in _round.players[seat].hand:
		var tid := int(id)
		if _round.wall.value(tid) == tile_val and pool.has(tid):
			return tid
	return -1


func _schedule_if_needed() -> void:
	if _round == null or _round.phase == "settled" or step_delay_s <= 0.0:
		return
	if _round.phase == "ready_draw":
		if _round.turn != 0:
			_timer.start(0.28)
		else:
			# Briefly show the ready draw, then trigger ready_draw finish on Seat 0
			_timer.start(0.32)
		return
	if _round.choices(0).is_empty():
		_timer.start(step_delay_s)


func _emit_state() -> void:
	if _round == null:
		return
	var view := _build_client_view()
	view_changed.emit(view)
	step_changed.emit(current_step_info())
	if _round.phase == "settled" and not _settled_emitted:
		_settled_emitted = true
		stage_cleared.emit(_build_cleared_summary(view.get("settlement", {})))


func _build_client_view() -> Dictionary:
	var seats := []
	var labels := [str(_profile.get("nickname", "牌友")), "陪练·南", "陪练·西", "陪练·北"]
	for s in 4:
		seats.append({
			"seat": s,
			"player_id": "tutorial-player" if s == 0 else "",
			"ai_id": -1 if s == 0 else s,
			"ai_difficulty": "medium",
			"nickname": labels[s],
			"avatar": int(_profile.get("avatar", 1)) if s == 0 else ((s % 5) + 2),
			"score": int(RulesConfig.START_SCORE),
			"ready": true,
			"connected": s == 0,
			"auto_play": false,
		})
	var round_snap: Dictionary = _round.snapshot_for(0)
	var out := {
		"seat": 0,
		"room": {
			"room_number": "教学",
			"room_name": str(stage.get("title", "新手教学")),
			"room_instance_id": _room_instance,
			"round_number": 1,
			"phase": Room.Phase.IN_ROUND,
			"owner_player_id": "tutorial-player",
			"dealer_seat": int(stage.get("dealer", 0)),
			"next_dealer_seat": int(stage.get("dealer", 0)),
			"chicken_multiplier": 1,
			"difficulty": "medium",
			"variant_id": Protocol.VARIANT_ID,
			"rules_version": Protocol.RULES_VERSION,
			"protocol_version": Protocol.PROTOCOL_VERSION,
			"record_version": Protocol.RECORD_VERSION,
			"seats": seats,
		},
		"round": round_snap,
	}
	if _round.phase == "settled":
		var facts := _round.settlement_facts()
		var ledger := Scoring.settle(facts)
		out["settlement"] = {
			"round_number": 1,
			"viewer_seat": 0,
			"ledger": ledger,
			"round_meta": facts.get("round_meta", {}),
			"seats": seats,
		}
	return out


func _build_cleared_summary(settlement: Dictionary) -> Dictionary:
	var ledger: Dictionary = settlement.get("ledger", {})
	var deltas: Array = ledger.get("deltas", [0, 0, 0, 0])
	var items_all: Array = ledger.get("items", [[], [], [], []])
	var winners: Array = ledger.get("winners", [])
	var own_items: Array = items_all[0] if items_all.size() > 0 else []
	var pattern_key := ""
	var facts := _round.settlement_facts()
	if not facts.is_empty():
		var p0: Dictionary = facts.players[0]
		var pat := RuleEngine.hand_pattern(p0.concealed, p0.melds, str(facts.round_meta.get("win_tile", "")))
		pattern_key = RuleEngine.special_pattern_key(pat)
		if pattern_key.is_empty():
			if pat.get("dragon_seven_pairs", false):
				pattern_key = "dragon_seven_pairs"
			elif pat.get("seven_pairs", false):
				pattern_key = "seven_pairs"
			elif pat.get("all_triplets", false):
				pattern_key = "all_triplets"
			elif pat.get("flush", false):
				pattern_key = "flush"
			elif pat.get("normal", false):
				pattern_key = "normal"

	var v_spec: Dictionary = stage.get("verify", {})
	var passed := true
	if bool(v_spec.get("must_win", true)) and not winners.has(0):
		passed = false
	var exp_pat: String = str(v_spec.get("expected_pattern", ""))
	if not exp_pat.is_empty() and pattern_key != exp_pat:
		passed = false
	var exp_act: String = str(v_spec.get("expected_action", ""))
	if not exp_act.is_empty() and exp_act not in _actions_taken:
		passed = false
	var exp_flag: String = str(v_spec.get("expected_flag", ""))
	if not exp_flag.is_empty() and _round != null:
		match exp_flag:
			"ready":
				if not bool(_round.players[0].ready):
					passed = false
			"kong_draw":
				if int(_round.round_meta.get("kong_draw_seat", -1)) != 0:
					passed = false
			"robbed_kong":
				if not bool(_round.round_meta.get("robbed_kong", false)):
					passed = false
			"charge_chicken":
				var cc: Dictionary = _round.round_meta.get("charge_chickens", {})
				if int(cc.get("tiao1", {}).get("owner", -1)) != 0:
					passed = false

	var formatted_items: Array[String] = []
	for item in own_items:
		var amt := int(round(float(item.get("amount", 0.0))))
		var sign_str := "+" if amt >= 0 else ""
		formatted_items.append("%s：%s%d" % [str(item.get("label", "")), sign_str, amt])

	return {
		"stage_id": str(stage.get("id", "")),
		"title": str(stage.get("title", "")),
		"passed": passed,
		"net_delta": int(round(float(deltas[0]))),
		"pattern_key": pattern_key,
		"flip_tile": str(_round.round_meta.get("flip_tile", "")),
		"items": formatted_items,
		"actions_taken": _actions_taken.duplicate(),
	}
