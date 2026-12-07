extends RefCounted
## The action comes from the production AI. When the self-learned MasterPolicy
## is active, teaching also provides Top-K EV deltas and Anshun-specific reasons.

const Ai = preload("res://src/ai/AiPlayer.gd")
const ProSearch = preload("res://src/ai/ProSearch.gd")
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
	var base_dealin := -1.0
	var base_meta: Dictionary = {}
	var master = Ai.pro_policy() if level == "pro" else Ai.master_policy() if level == "high" else null
	if master != null and master.loaded:
		var eval := ProSearch.evaluate(view, master) if (level == "pro" and master.model_version in [2, 3]) else master.evaluate(view)
		var ranked: Array = eval.get("ranked", [])
		if not ranked.is_empty():
			var top_q := float(ranked[0].q_points)
			var chosen_item: Dictionary = find_candidate(ranked, action, id, tile)
			var alt_item: Dictionary = ranked[1] if ranked.size() >= 2 else {}
			if not chosen_item.is_empty() and str(chosen_item.action) != str(ranked[0].action) or (not chosen_item.is_empty() and str(chosen_item.tile) != str(ranked[0].tile)):
				alt_item = ranked[0]
			var active_item: Dictionary = chosen_item if not chosen_item.is_empty() else ranked[0]
			base_dealin = float(active_item.get("p_dealin", -1.0))
			base_meta = active_item.get("meta", {})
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
			var reasons := build_reasons(active_item, alt_item)
			result["coach_mode"] = "pro" if level == "pro" else "master"
			result["v_points"] = float(eval.get("v_points", 0.0))
			result["top_choices"] = top_choices
			result["reasons"] = reasons
			result["coach_summary"] = build_coach_summary(message, top_choices, reasons)
	result["advice_detail"] = analyze_option(view, action, tile, base_dealin, base_meta)
	result["opponent_notes"] = analyze_opponents(view)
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
		reasons.append(("马上报听，后面还有 %d 张牌能胡" % outs) if outs > 0 else "可以直接报听叫牌")
	elif action in ["discard", "pong"]:
		var verb := "碰完" if action == "pong" else "打完"
		if dist == 0:
			reasons.append(("%s就能听牌，还有 %d 张胡牌机会" % [verb, outs]) if outs > 0 else ("%s就能听牌" % verb))
		elif dist == 1:
			reasons.append(("再摸 1 张就能听牌，有 %d 张有用牌可上手" % outs) if outs > 0 else "再摸 1 张就能听牌")
		elif dist > 1:
			reasons.append(("离听牌还差 %d 手，有 %d 张有用牌能帮上忙" % [dist, outs]) if outs > 0 else ("离听牌还差 %d 手，先把闲牌理顺" % dist))
	elif action in ["kong", "concealed_kong", "add_kong"]:
		reasons.append("杠了稳拿豆分，还能多摸一张牌")
	elif action == "pass":
		reasons.append("先不急着碰杠，留着手里的牌更好凑牌")
	elif action in ["win", "self_win"]:
		reasons.append("已经成牌，直接胡牌收分")

	var alt_meta: Dictionary = compare_item.get("meta", {}) if not compare_item.is_empty() else {}
	var chicken_ev := float(meta.get("chicken_ev_delta", 0.0))
	var alt_chicken := float(alt_meta.get("chicken_ev_delta", 0.0))
	if chicken_ev > 1.0:
		reasons.append("这手能顺带多赚约 %d 分鸡牌分" % int(roundf(chicken_ev)))
	elif chicken_ev >= 0.0 and alt_chicken <= -2.0 and not compare_item.is_empty():
		reasons.append("能保住手里的鸡牌，不白送冲锋鸡")
	elif bool(meta.get("live_charge", false)):
		var best_tile := str(best.get("tile", ""))
		var charge_label := "幺鸡" if best_tile == "tiao1" else "八筒" if best_tile == "tong8" else "鸡牌"
		reasons.append("这是第一张%s，打出可能算冲锋鸡，要权衡值不值" % charge_label)

	if float(meta.get("pattern_potential", 0.0)) >= 10.0:
		reasons.append("保留了做清一色、大对子或七对的大牌机会")

	if action in ["discard", "ready"]:
		var seen_cnt := int(meta.get("seen_count", 0))
		if p_dealin >= 0.12:
			reasons.append("这张牌点炮风险比较大，出牌时要小心")
		elif p_dealin >= 0.08:
			reasons.append("桌上有危险信号，出这张稍微留意点炮")
		elif threat >= 0.40:
			if bool(meta.get("discarded_by_others", false)) or seen_cnt >= 3:
				reasons.append("桌面上已经见过，打这张比较安全，不容易点炮")
			else:
				reasons.append("对面看着快听牌了，打这张相对稳妥些")

	if not compare_item.is_empty():
		var gap := float(best.get("q_points", 0.0)) - float(compare_item.get("q_points", 0.0))
		var alt_label := format_choice_label(str(compare_item.action), str(compare_item.tile))
		if gap >= 2.0:
			reasons.append("比「%s」明显更划算" % alt_label)
		elif gap >= 0.5:
			reasons.append("整体比「%s」稳妥一些" % alt_label)

	return reasons


static func build_coach_summary(base_message: String, top_choices: Array, reasons: PackedStringArray) -> String:
	if reasons.is_empty():
		return base_message
	var shown := PackedStringArray()
	for i in mini(2, reasons.size()):
		shown.append(reasons[i])
	var body := "；".join(shown)
	var head := base_message.trim_suffix("。")
	if not top_choices.is_empty():
		var first: Dictionary = top_choices[0]
		var lbl := str(first.get("label", ""))
		if not lbl.is_empty():
			head = ("建议先" + lbl) if str(first.get("action", "")) == "pass" else ("建议" + lbl)
	var summary := head + "：" + body + "。"
	if summary.length() <= base_message.length():
		summary = base_message.trim_suffix("。") + "，" + body + "。"
	return summary


static func tile_name(tile: String) -> String:
	return tile.right(1) + str({"wan": "万", "tiao": "条", "tong": "筒"}[tile.left(-1)])


static func _name(tile: String) -> String:
	return tile_name(tile)


static func _suit_cn(suit: String) -> String:
	match suit:
		"wan": return "万子"
		"tiao": return "条子"
		"tong": return "筒子"
	return suit


static func _visible_counts(view: Dictionary, viewer: int) -> Dictionary:
	var seen: Dictionary = {}
	var players: Array = view.get("players", [])
	for i in players.size():
		var p: Dictionary = players[i]
		if i == viewer:
			for f in p.get("hand", []):
				var v: String = str(f.get("value", ""))
				if Catalog.valid_value(v):
					seen[v] = int(seen.get(v, 0)) + 1
		for d in p.get("discards", []):
			var v: String = str(d.get("value", ""))
			if Catalog.valid_value(v):
				seen[v] = int(seen.get(v, 0)) + 1
		for m in p.get("melds", []):
			var v: String = str(m.get("tile", ""))
			if Catalog.valid_value(v):
				var kind: String = str(m.get("kind", "pong"))
				var cnt: int = 4 if kind.contains("kong") else 3
				seen[v] = int(seen.get(v, 0)) + cnt
	return seen


static func analyze_option(view: Dictionary, action: String, tile: String, p_dealin: float = -1.0, meta: Dictionary = {}) -> Dictionary:
	var players: Array = view.get("players", [])
	var viewer: int = int(view.get("viewer_seat", 0))
	if viewer < 0 or viewer >= players.size():
		return {}
	var me: Dictionary = players[viewer]
	var concealed: Array = []
	for f in me.get("hand", []):
		var v: String = str(f.get("value", ""))
		if Catalog.valid_value(v):
			concealed.append(v)
	var melds: Array = []
	for m in me.get("melds", []):
		melds.append(m)

	var seen: Dictionary = _visible_counts(view, viewer)
	var after_hand: Array = concealed.duplicate()
	var after_melds: Array = melds.duplicate()
	if action in ["discard", "ready"] and Catalog.valid_value(tile):
		after_hand.erase(tile)
	elif action == "pong" and Catalog.valid_value(tile):
		after_hand.erase(tile)
		after_hand.erase(tile)
		after_melds.append({"kind": "pong", "tile": tile, "concealed": false})
	elif action == "kong" and Catalog.valid_value(tile):
		for _k in 3:
			after_hand.erase(tile)
		after_melds.append({"kind": "kong", "tile": tile, "concealed": false})
	elif action == "concealed_kong" and Catalog.valid_value(tile):
		for _k in 4:
			after_hand.erase(tile)
		after_melds.append({"kind": "concealed_kong", "tile": tile, "concealed": true})
	elif action == "add_kong" and Catalog.valid_value(tile):
		after_hand.erase(tile)

	var shanten: int = Shanten.shanten(after_hand, after_melds)
	var wait_tiles: Array = []
	var total_remaining: int = 0
	var total_types: int = 0
	var status_text: String = ""

	if action in ["win", "self_win"]:
		shanten = -1
		status_text = "直接胡牌"
	elif shanten == 0:
		var waits: Array = Rules.waiting_tiles(after_hand, after_melds)
		waits = Tiles.sort_hand(waits)
		total_types = waits.size()
		for w_raw in waits:
			var w: String = str(w_raw)
			var rem: int = maxi(0, 4 - int(seen.get(w, 0)))
			total_remaining += rem
			wait_tiles.append({"tile": w, "remaining": rem})
		if total_types > 0:
			status_text = "听 %d 种牌，共剩 %d 张" % [total_types, total_remaining]
		else:
			status_text = "已听牌"
	else:
		var adv: Array = []
		for suit in Catalog.SUITS:
			for num in range(1, 10):
				var cand: String = suit + str(num)
				var rem: int = maxi(0, 4 - int(seen.get(cand, 0)))
				if rem <= 0:
					continue
				var probe: Array = after_hand.duplicate()
				probe.append(cand)
				if Shanten.shanten(probe, after_melds) < shanten:
					total_types += 1
					total_remaining += rem
					adv.append({"tile": cand, "remaining": rem})
		adv.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if int(a.remaining) != int(b.remaining):
				return int(a.remaining) > int(b.remaining)
			return str(a.tile) < str(b.tile)
		)
		wait_tiles = adv.slice(0, mini(6, adv.size()))
		if total_remaining > 0:
			status_text = "差 %d 手听牌，共 %d 张进张" % [shanten, total_remaining]
		else:
			status_text = "差 %d 手听牌" % shanten

	var risk_level: String = "medium"
	var risk_text: String = "风险适中"
	if action in ["discard", "ready"] and Catalog.valid_value(tile):
		var opp_ready: bool = false
		var opp_discarded: bool = false
		var seen_outside: int = 0
		for i in players.size():
			if i == viewer:
				continue
			var p: Dictionary = players[i]
			if bool(p.get("ready", false)):
				opp_ready = true
			for d in p.get("discards", []):
				if str(d.get("value", "")) == tile:
					opp_discarded = true
					seen_outside += 1
			for m in p.get("melds", []):
				if str(m.get("tile", "")) == tile:
					seen_outside += 4 if str(m.get("kind", "")).contains("kong") else 3
		var rank_num: int = int(tile.right(1))
		var is_middle: bool = rank_num >= 3 and rank_num <= 7
		if p_dealin >= 0.14 or (opp_ready and not opp_discarded and seen_outside == 0 and is_middle):
			risk_level = "high"
			risk_text = "高风险（对手已听/中张生张，易点炮）" if opp_ready else "高风险（生张易点炮）"
		elif p_dealin >= 0.08 or (opp_ready and not opp_discarded and seen_outside <= 1):
			risk_level = "medium"
			risk_text = "中风险（有放铳可能，出牌留意）"
		elif opp_discarded or seen_outside >= 2 or (p_dealin >= 0.0 and p_dealin < 0.03):
			risk_level = "low"
			risk_text = "低风险（桌面熟张，较安全）" if opp_discarded or seen_outside >= 2 else "低风险（较安全）"
		else:
			risk_level = "low" if not is_middle else "medium"
			risk_text = "较低风险（边张相对稳妥）" if not is_middle else "风险适中（中张生张）"
	elif action in ["pong", "kong", "concealed_kong", "add_kong"]:
		risk_level = "low"
		risk_text = "主动进张/拿豆，注意留好退路"
	elif action == "pass":
		risk_level = "low"
		risk_text = "过牌保留手牌灵活度，较稳妥"
	elif action in ["win", "self_win"]:
		risk_level = "low"
		risk_text = "直接胡牌，无风险"

	return {
		"shanten": shanten,
		"wait_tiles": wait_tiles,
		"total_types": total_types,
		"total_remaining": total_remaining,
		"status_text": status_text,
		"risk_level": risk_level,
		"risk_text": risk_text,
	}


static func analyze_opponents(view: Dictionary) -> Array[String]:
	var notes: Array[String] = []
	var players: Array = view.get("players", [])
	var viewer: int = int(view.get("viewer_seat", 0))
	if players.size() != 4 or viewer < 0 or viewer >= 4:
		return notes
	var rel_names: Array[String] = ["本家", "下家", "对家", "上家"]
	for offset in range(1, 4):
		var seat: int = (viewer + offset) % 4
		var p: Dictionary = players[seat]
		var rel: String = rel_names[offset]
		var suit_discards: Dictionary = {"wan": 0, "tiao": 0, "tong": 0}
		var total_d: int = 0
		for d in p.get("discards", []):
			var v: String = str(d.get("value", ""))
			if Catalog.valid_value(v):
				var s: String = v.left(-1)
				suit_discards[s] = int(suit_discards.get(s, 0)) + 1
				total_d += 1
		var meld_suits: Dictionary = {}
		for m in p.get("melds", []):
			var v: String = str(m.get("tile", ""))
			if Catalog.valid_value(v):
				var s: String = v.left(-1)
				meld_suits[s] = int(meld_suits.get(s, 0)) + 1
		var want_suits: Array[String] = []
		if total_d >= 4:
			for s in Catalog.SUITS:
				var c: int = int(suit_discards.get(s, 0))
				if c == 0 or (c == 1 and total_d >= 7):
					want_suits.append(_suit_cn(s))
		for s in meld_suits.keys():
			var cn: String = _suit_cn(str(s))
			if not want_suits.has(cn):
				want_suits.append(cn)
		var is_ready: bool = bool(p.get("ready", false))
		if is_ready:
			if not want_suits.is_empty():
				notes.append("%s已报听，少打%s，留意%s" % [rel, "、".join(want_suits), "、".join(want_suits)])
			else:
				notes.append("%s已报听，高危生张慎打" % rel)
		elif not meld_suits.is_empty():
			var m_names: Array[String] = []
			for s in meld_suits.keys():
				m_names.append(_suit_cn(str(s)))
			notes.append("%s已有%s碰杠，可能需要%s" % [rel, "、".join(m_names), "、".join(m_names)])
		elif total_d >= 4 and want_suits.size() == 1:
			notes.append("%s弃牌未见%s，可能留着做%s" % [rel, want_suits[0], want_suits[0]])
	if notes.is_empty():
		notes.append("对手弃牌尚少，暂无明显做牌倾向")
	return notes
