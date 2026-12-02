extends RefCounted
## The action comes from the production AI. When the self-learned MasterPolicy
## is active, teaching also provides Top-K EV deltas and Anshun-specific reasons.

const Ai = preload("res://src/ai/AiPlayer.gd")
const Observation = preload("res://src/ai/AiObservation.gd")
const Shanten = preload("res://src/anshun/scoring/Shanten.gd")
const Rules = preload("res://src/anshun/scoring/RuleEngine.gd")
const Catalog = preload("res://src/domain/TileCatalog.gd")
const Tiles = preload("res://src/anshun/scoring/Tiles.gd")
const TURN_ACTIONS := ["discard", "ready", "add_kong", "concealed_kong", "self_win", "pass"]
const RESPONSES := ["win", "kong", "pong", "pass"]


static func _fields(source: Dictionary, names: Array) -> Dictionary:
	var result := {}
	for key in names:
		if source.has(key):
			result[key] = source[key]
	return result


static func _tile_id(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(value) and value >= 0 and value < Catalog.COUNT and value == floorf(value)


## Mask again before crossing the worker boundary. Clock, wall slots, visual keys,
## credentials, selections and mouse motion are not decision inputs.
static func job_for(full_view: Dictionary, level: String) -> Dictionary:
	var room: Dictionary = full_view.get("room", {})
	var state: Dictionary = full_view.get("round", {})
	var seat := int(full_view.get("seat", -1))
	var choices: Dictionary = state.get("choices", {})
	var actions: Array = choices.get("actions", [])
	var prompt := int(state.get("prompt_id", -1))
	var phase: String = state.get("phase", "")
	if full_view.get("paused", false) or seat not in range(4) or state.get("viewer_seat") != seat or level not in Ai.DIFFICULTIES or actions.is_empty():
		return {}
	if room.get("room_instance_id", "") == "" or room.get("round_number", 0) < 1 or prompt < 0 or choices.get("prompt_id") != prompt:
		return {}
	if phase not in ["turn", "response"] or (phase == "turn" and state.get("turn") != seat) or state.get("players", []).size() != 4:
		return {}
	var legal := {"actions": actions.duplicate(), "prompt_id": prompt}
	for action in actions:
		if action not in (TURN_ACTIONS if phase == "turn" else RESPONSES):
			return {}
		if action in ["discard", "ready", "add_kong", "concealed_kong"]:
			var ids: Array = choices.get(action + "_ids", [])
			if ids.is_empty() or not ids.all(_tile_id):
				return {}
			legal[action + "_ids"] = ids.map(func(id): return int(id))
	if phase == "response":
		if choices.get("source", -1) not in range(4) or choices.source == seat or not Catalog.valid_value(choices.get("value", "")) or not _tile_id(choices.get("tile_id")):
			return {}
		legal.merge(_fields(choices, ["source", "value", "tile_id"]))
	var safe := _fields(state, ["phase", "viewer_seat", "wall_remaining", "chicken_multiplier", "draw_kind"])
	safe.choices = legal
	safe.last_discard = _fields(state.get("last_discard", {}), ["seat", "tile", "tile_id", "after_kong", "kong_kind"])
	safe.charge_chickens = {}
	var charges: Dictionary = state.get("charge_chickens", {})
	for tile in ["tiao1", "tong8"]:
		if charges.has(tile):
			safe.charge_chickens[tile] = _fields(charges[tile], ["owner", "location", "discard_id"])
	safe.players = []
	for position in 4:
		var row: Dictionary = state.players[position]
		if row.get("seat") != position:
			return {}
		var player := _fields(row, ["seat", "ready", "discard_count"])
		player.hand = []
		if position == seat:
			for face in row.hand:
				player.hand.append({"id": int(face.id), "value": face.value})
		player.discards = row.discards.map(func(face): return {"id": int(face.id), "value": face.value})
		player.melds = []
		for meld in row.melds:
			var visible: bool = position == seat or not meld.get("concealed", false) or (meld.has("formed_at") and row.discard_count >= meld.formed_at + 2)
			player.melds.append(_fields(meld, ["kind", "concealed", "tile", "from_seat", "formed_at"] if visible else ["kind", "concealed"]))
		safe.players.append(player)
	return {"room_instance_id": room.room_instance_id, "round_number": int(room.round_number), "seat": seat, "prompt_id": prompt, "view": safe}


static func recommend_one(view: Dictionary, level: String) -> Dictionary:
	return explain(view, level, Ai.decide(view, level))


static func explain(view: Dictionary, level: String, decision: Dictionary) -> Dictionary:
	var legal: Dictionary = view.choices
	var action: String = decision.get("action", "")
	var id: int = decision.get("tile_id", -1)
	if decision.get("prompt_id", -1) != legal.prompt_id or not legal.actions.has(action):
		return {}
	var tile := ""
	var message := ""
	if view.phase == "response":
		if id != legal.tile_id:
			return {}
		tile = legal.value
		var name := _name(tile)
		message = {"win": "这张%s可以胡。", "kong": "%s可以明杠。", "pong": "%s可以碰。", "pass": "先过这张%s。"}[action] % name
	elif action in ["self_win", "pass"]:
		if id != -1:
			return {}
		message = "可以自摸。" if action == "self_win" else "这次可以过。"
	else:
		if not legal.get(action + "_ids", []).has(id):
			return {}
		var observation := Observation.new(view)
		tile = observation.own_values.get(id, "")
		if not Catalog.valid_value(tile):
			return {}
		var name := _name(tile)
		match action:
			"ready": message = "打%s报听。" % name
			"concealed_kong": message = "%s可以暗杠。" % name
			"add_kong": message = "%s可以加杠。" % name
			"discard":
				var player: Dictionary = observation.players[observation.viewer_seat]
				var after: Array = player.concealed.duplicate()
				after.erase(tile)
				var distance := Shanten.shanten(after, player.melds)
				message = "先打" + name
				if distance > 0:
					message += "，至少还差%d张叫牌" % distance
				elif distance == 0:
					var seen := Ai.new(level)._seen_map(observation, observation.viewer_seat)
					if Rules.waiting_tiles(after, player.melds).any(func(value): return seen.get(value, 0) < 4):
						message += "，打完就能叫牌"
				message += "。"

	var result := {"prompt_id": legal.prompt_id, "action": action, "tile_id": id, "tile": tile, "message": message}
	var master = Ai.pro_policy() if level == "pro" else Ai.master_policy() if level == "high" else null
	if master != null and master.loaded:
		var eval := master.evaluate(view)
		var ranked: Array = eval.get("ranked", [])
		if not ranked.is_empty():
			var top_q := float(ranked[0].q_points)
			var chosen_item: Dictionary = find_candidate(ranked, action, id, tile)
			var alt_item: Dictionary = ranked[1] if ranked.size() >= 2 else {}
			if not chosen_item.is_empty() and str(chosen_item.action) != str(ranked[0].action) or (not chosen_item.is_empty() and str(chosen_item.tile) != str(ranked[0].tile)):
				alt_item = ranked[0]
			var top_choices := []
			for i in mini(3, ranked.size()):
				var item: Dictionary = ranked[i]
				top_choices.append({
					"action": item.action,
					"tile_id": item.tile_id,
					"tile": item.tile,
					"label": format_choice_label(str(item.action), str(item.tile)),
					"q_points": float(item.q_points),
					"delta_q": top_q - float(item.q_points),
					"prob": float(item.prob),
					"p_ready": float(item.p_ready),
					"p_dealin": float(item.p_dealin),
				})
			var reasons := build_reasons(chosen_item if not chosen_item.is_empty() else ranked[0], alt_item)
			result["coach_mode"] = "pro" if level == "pro" else "master"
			result["v_points"] = float(eval.get("v_points", 0.0))
			result["top_choices"] = top_choices
			result["reasons"] = reasons
			result["coach_summary"] = build_coach_summary(message, top_choices, reasons)
	return result


static func find_candidate(ranked: Array, action: String, tile_id: int, tile: String = "") -> Dictionary:
	for item in ranked:
		if str(item.action) != action:
			continue
		if action == "pass" or int(item.tile_id) == tile_id or (tile != "" and str(item.tile) == tile):
			return item
	return {}


static func format_choice_label(action: String, tile: String) -> String:
	var n := tile_name(tile) if Catalog.valid_value(tile) else ""
	match action:
		"discard": return "打" + n
		"ready": return "打%s报听" % n
		"pong": return "碰" + n
		"kong": return "明杠" + n
		"concealed_kong": return "暗杠" + n
		"add_kong": return "加杠" + n
		"pass": return "过" if n.is_empty() else ("过" + n)
		"self_win": return "自摸"
		"win": return "胡" + n
	return action


static func build_reasons(best: Dictionary, compare_item: Dictionary = {}) -> PackedStringArray:
	var reasons := PackedStringArray()
	if best.is_empty():
		return reasons
	var action := str(best.get("action", ""))
	var meta: Dictionary = best.get("meta", {})
	var dist := int(meta.get("shanten_after", 0))
	var outs := int(meta.get("outs", 0))
	var p_dealin := float(best.get("p_dealin", 0.0))
	var threat := float(meta.get("threat", 0.0))

	if action == "ready":
		reasons.append("效率：立即报听（有效进张 %d 张）" % outs)
	elif action in ["discard", "pong"]:
		if dist == 0:
			reasons.append("效率：听牌（有效进张 %d 张）" % outs)
		elif dist > 0:
			reasons.append("效率：%d 向听（有效进张 %d 张）" % [dist, outs])
	elif action in ["kong", "concealed_kong", "add_kong"]:
		reasons.append("杠牌收益：保底加分并多摸一张补张")
	elif action == "pass":
		reasons.append("节奏：过牌保持手牌完整与灵活度")

	var alt_meta: Dictionary = compare_item.get("meta", {}) if not compare_item.is_empty() else {}
	var chicken_ev := float(meta.get("chicken_ev_delta", 0.0))
	var alt_chicken := float(alt_meta.get("chicken_ev_delta", 0.0))
	if chicken_ev > 1.0:
		reasons.append("捉鸡：收益约 +%d 分" % int(roundf(chicken_ev)))
	elif chicken_ev >= 0.0 and alt_chicken <= -2.0 and not compare_item.is_empty():
		reasons.append("捉鸡：保住手内鸡牌（避开冲锋鸡亏损）")
	elif bool(meta.get("live_charge", false)):
		reasons.append("提示：该牌为首张幺鸡/八筒，注意冲锋鸡得失")

	if float(meta.get("pattern_potential", 0.0)) >= 10.0:
		reasons.append("牌型：保留大对子/清一色/七对路线")

	if action in ["discard", "ready"]:
		var seen_cnt := int(meta.get("seen_count", 0))
		if p_dealin >= 0.08:
			reasons.append("防守：放炮风险偏高（约 %.0f%%）" % (p_dealin * 100.0))
		elif threat >= 0.40:
			if bool(meta.get("discarded_by_others", false)) or seen_cnt >= 3:
				reasons.append("防守：他家打过/已见 %d 张，相对安全（风险 %.0f%%）" % [seen_cnt, p_dealin * 100.0])
			else:
				reasons.append("防守：对手已见威胁，估计放炮风险 %.0f%%" % (p_dealin * 100.0))

	if not compare_item.is_empty():
		var gap := float(best.get("q_points", 0.0)) - float(compare_item.get("q_points", 0.0))
		if gap >= 0.5:
			reasons.append("对比：比「%s」期望高 +%.1f 分" % [format_choice_label(str(compare_item.action), str(compare_item.tile)), gap])

	return reasons


static func build_coach_summary(base_message: String, top_choices: Array, reasons: PackedStringArray) -> String:
	var head := base_message
	if top_choices.size() >= 2:
		var first: Dictionary = top_choices[0]
		var second: Dictionary = top_choices[1]
		var gap := float(first.q_points) - float(second.q_points)
		if absf(gap) >= 0.3:
			head += "（较「%s」+%.1f分）" % [str(second.label), gap]
	if reasons.is_empty():
		return head
	var shown := PackedStringArray()
	for i in mini(2, reasons.size()):
		shown.append(reasons[i])
	return head + "\n" + " ｜ ".join(shown)


static func tile_name(tile: String) -> String:
	return tile.right(1) + str({"wan": "万", "tiao": "条", "tong": "筒"}[tile.left(-1)])


static func _name(tile: String) -> String:
	return tile_name(tile)
