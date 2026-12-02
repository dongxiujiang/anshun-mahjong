extends RefCounted
## 公开局面与跨牌共享候选动作特征提取器（零暗牌/牌墙泄露，线程安全）。

const Tiles := preload("res://src/anshun/scoring/Tiles.gd")
const Shanten := preload("res://src/anshun/scoring/Shanten.gd")
const RuleEngine := preload("res://src/anshun/scoring/RuleEngine.gd")
const Observation := preload("res://src/ai/AiObservation.gd")
const ValueModel := preload("res://src/ai/AiValueModel.gd")

const STATE_DIM := 148
const ACTION_DIM := 24
const TILE_COUNT := 27
const ACTION_ORDER := [
	"self_win",
	"win",
	"ready",
	"discard",
	"concealed_kong",
	"add_kong",
	"kong",
	"pong",
	"pass",
]
const ACTION_TYPE_SLOT := {
	"discard": 0,
	"ready": 1,
	"pong": 2,
	"kong": 3,
	"add_kong": 4,
	"concealed_kong": 5,
	"pass": 6,
	"win": 7,
	"self_win": 7,
}


static func extract(view: Dictionary) -> Dictionary:
	var observation := Observation.new(view)
	var seat := observation.viewer_seat
	if seat < 0 or seat >= observation.players.size():
		return {"state": PackedFloat32Array(), "candidates": []}

	var own_player: Dictionary = observation.players[seat]
	var own_hand: Array = own_player.concealed
	var own_melds: Array = own_player.melds
	var own_counts := Tiles.hand_to_counts_array(own_hand)

	var seen := {}
	var seen_arr := PackedFloat32Array()
	seen_arr.resize(TILE_COUNT)
	var other_discard := PackedFloat32Array()
	other_discard.resize(TILE_COUNT)
	var recent_discard := PackedFloat32Array()
	recent_discard.resize(TILE_COUNT)

	var max_opp_ready := 0.0
	var opp_ready_count := 0.0
	var max_opp_melds := 0.0

	for p in observation.players:
		var p_seat := int(p.seat)
		var is_own := p_seat == seat
		var discards: Array = p.discards
		for t in discards:
			var tile_str := str(t)
			seen[tile_str] = int(seen.get(tile_str, 0)) + 1
			if not is_own:
				other_discard[Tiles.value_index(tile_str)] = 1.0
		if not is_own and not discards.is_empty():
			var last_idx := Tiles.value_index(str(discards[discards.size() - 1]))
			recent_discard[last_idx] = minf(1.0, recent_discard[last_idx] + 0.5)
			if discards.size() >= 2:
				var prev_idx := Tiles.value_index(str(discards[discards.size() - 2]))
				recent_discard[prev_idx] = minf(1.0, recent_discard[prev_idx] + 0.25)

		for meld in p.melds:
			var m_tile := str(meld.get("tile", "hidden0"))
			if m_tile != "hidden0" and m_tile != "":
				var cnt := 3 if str(meld.get("kind", "")) == "pung" else 4
				seen[m_tile] = int(seen.get(m_tile, 0)) + cnt

		if not is_own:
			if bool(p.ready):
				max_opp_ready = 1.0
				opp_ready_count += 1.0
			max_opp_melds = maxf(max_opp_melds, float(p.melds.size()))

	for t in own_hand:
		var tile_str := str(t)
		seen[tile_str] = int(seen.get(tile_str, 0)) + 1

	var last_disc_tile := str(observation.last_discard.get("tile", ""))
	if last_disc_tile != "" and last_disc_tile != "hidden0":
		var li := Tiles.value_index(last_disc_tile)
		recent_discard[li] = minf(1.0, recent_discard[li] + 0.5)

	var resp_tile := str(observation.choices.get("value", ""))
	if str(view.get("phase", "")) == "response" and resp_tile != "":
		if int(observation.choices.get("source", -1)) != seat:
			other_discard[Tiles.value_index(resp_tile)] = 1.0
			recent_discard[Tiles.value_index(resp_tile)] = minf(1.0, recent_discard[Tiles.value_index(resp_tile)] + 0.5)

	for i in TILE_COUNT:
		seen_arr[i] = minf(1.0, float(seen.get(Tiles.from_index(i), 0)) / 4.0)

	var state := PackedFloat32Array()
	state.resize(STATE_DIM)

	# 0..26: own concealed counts / 4
	for i in TILE_COUNT:
		state[i] = float(own_counts[i]) / 4.0

	# 27..53: own meld tile counts / 4
	for meld in own_melds:
		var m_tile := str(meld.get("tile", ""))
		if m_tile != "" and m_tile != "hidden0":
			var idx := 27 + Tiles.value_index(m_tile)
			var cnt := 3 if str(meld.get("kind", "")) == "pung" else 4
			state[idx] = minf(1.0, state[idx] + float(cnt) / 4.0)

	# 54..80: seen counts / 4
	# 81..107: other discarded binary
	# 108..134: recent discard recency
	for i in TILE_COUNT:
		state[54 + i] = seen_arr[i]
		state[81 + i] = other_discard[i]
		state[108 + i] = recent_discard[i]

	# 135..147: Anshun game-state scalars (13 floats)
	var charge_tiao1: Dictionary = observation.charge_chickens.get("tiao1", {})
	var charge_tong8: Dictionary = observation.charge_chickens.get("tong8", {})
	state[135] = clampf(float(observation.wall_remaining) / 55.0, 0.0, 1.0)
	state[136] = 1.0 if bool(own_player.ready) else 0.0
	state[137] = minf(1.0, float(own_melds.size()) / 4.0)
	state[138] = 1.0 if int(charge_tiao1.get("owner", -1)) == seat else 0.0
	state[139] = 1.0 if (charge_tiao1.has("owner") and int(charge_tiao1.get("owner", -1)) != seat) else 0.0
	state[140] = 1.0 if int(charge_tong8.get("owner", -1)) == seat else 0.0
	state[141] = 1.0 if (charge_tong8.has("owner") and int(charge_tong8.get("owner", -1)) != seat) else 0.0
	state[142] = max_opp_ready
	state[143] = clampf(opp_ready_count / 3.0, 0.0, 1.0)
	state[144] = clampf(max_opp_melds / 4.0, 0.0, 1.0)
	state[145] = clampf(float(own_player.discard_count) / 18.0, 0.0, 1.0)
	state[146] = 1.0 if str(view.get("phase", "")) == "response" else 0.0
	state[147] = 1.0 if str(observation.draw_kind) != "none" else 0.0

	# Enumerate unique legal candidates deterministically.
	var choices := observation.choices
	var legal_actions: Array = choices.get("actions", [])
	var raw_candidates: Array = []

	for action in ACTION_ORDER:
		if not legal_actions.has(action):
			continue
		if action in ["discard", "ready", "add_kong", "concealed_kong"]:
			var seen_vals := {}
			var ids: Array = choices.get(action + "_ids", [])
			for raw_id in ids:
				var tid := int(raw_id)
				var val := str(observation.own_values.get(tid, ""))
				if val == "" or seen_vals.has(val):
					continue
				seen_vals[val] = true
				raw_candidates.append({"action": action, "tile_id": tid, "tile": val})
		elif action in ["pong", "kong", "win"]:
			raw_candidates.append({
				"action": action,
				"tile_id": int(choices.get("tile_id", -1)),
				"tile": str(choices.get("value", "")),
			})
		elif action == "pass":
			raw_candidates.append({
				"action": "pass",
				"tile_id": int(choices.get("tile_id", -1)),
				"tile": str(choices.get("value", "")),
			})
		else:
			raw_candidates.append({
				"action": action,
				"tile_id": -1,
				"tile": "",
			})

	# Compute shared hand shape baseline before picking action.
	var base_shanten := 8
	if str(view.get("phase", "")) == "turn" and own_hand.size() % 3 == 2:
		var uniq := Tiles.to_counts(own_hand)
		for t in uniq:
			var h_try := own_hand.duplicate()
			h_try.erase(t)
			base_shanten = mini(base_shanten, Shanten.shanten(h_try, own_melds))
	else:
		base_shanten = Shanten.shanten(own_hand, own_melds)

	var shape_cache := {}
	var threat_score := max_opp_ready * 0.7 + 0.3 * clampf(max_opp_melds / 4.0, 0.0, 1.0)
	if max_opp_melds >= 3.0:
		threat_score = maxf(threat_score, 0.8)

	var candidates: Array = []
	for rc in raw_candidates:
		var action := str(rc.action)
		var tile := str(rc.tile)
		var shanten_after := base_shanten
		var outs := 0
		var chicken_ev_delta := 0.0
		var pattern_pot := 0.0
		var live_charge := 0.0

		if action in ["discard", "ready"]:
			if not shape_cache.has(tile):
				var after := own_hand.duplicate()
				after.erase(tile)
				var dist := Shanten.shanten(after, own_melds)
				var o := _effective_outs(after, own_melds, dist, seen)
				var pot := ValueModel.potential_pattern(after, own_melds)
				shape_cache[tile] = {"dist": dist, "outs": o, "pot": pot}
			var cached: Dictionary = shape_cache[tile]
			shanten_after = int(cached.dist)
			outs = int(cached.outs)
			pattern_pot = float(cached.pot)
			if Tiles.is_chicken(tile):
				var is_live := not observation.charge_chickens.has(tile)
				live_charge = 1.0 if is_live else 0.0
				chicken_ev_delta = -6.0 if is_live else -2.0
		elif action == "pong" and tile != "":
			var after_p := own_hand.duplicate()
			after_p.erase(tile)
			after_p.erase(tile)
			var melds_p := own_melds.duplicate(true)
			melds_p.append({"kind": "pung", "tile": tile})
			var best_d := 8
			var best_o := 0
			var best_pot := 0.0
			for d_tile in Tiles.to_counts(after_p):
				var rem := after_p.duplicate()
				rem.erase(d_tile)
				var dist_p := Shanten.shanten(rem, melds_p)
				var o_p := _effective_outs(rem, melds_p, dist_p, seen)
				if dist_p < best_d or (dist_p == best_d and o_p > best_o):
					best_d = dist_p
					best_o = o_p
					best_pot = ValueModel.potential_pattern(rem, melds_p)
			shanten_after = best_d
			outs = best_o
			pattern_pot = best_pot
			if Tiles.is_chicken(tile):
				chicken_ev_delta = 3.0
		elif action in ["kong", "concealed_kong", "add_kong"] and tile != "":
			var after_k := own_hand.duplicate()
			var remove_n := 1 if action == "add_kong" else (4 if action == "concealed_kong" else 3)
			for _i in remove_n:
				after_k.erase(tile)
			var melds_k := own_melds.duplicate(true)
			if action == "add_kong":
				for m in melds_k:
					if str(m.get("tile", "")) == tile and str(m.get("kind", "")) == "pung":
						m["kind"] = "kong"
			else:
				melds_k.append({"kind": "kong", "tile": tile, "concealed": action == "concealed_kong"})
			shanten_after = Shanten.shanten(after_k, melds_k)
			outs = _effective_outs(after_k, melds_k, shanten_after, seen)
			pattern_pot = ValueModel.potential_pattern(after_k, melds_k)
			chicken_ev_delta = 8.0 if Tiles.is_chicken(tile) else 4.0
		elif action == "pass":
			shanten_after = base_shanten
			outs = _effective_outs(own_hand, own_melds, shanten_after, seen)
			pattern_pot = ValueModel.potential_pattern(own_hand, own_melds)
		elif action in ["win", "self_win"]:
			shanten_after = -1
			outs = 40
			pattern_pot = 24.0

		var fv := PackedFloat32Array()
		fv.resize(ACTION_DIM)
		fv[int(ACTION_TYPE_SLOT.get(action, 6))] = 1.0

		var idx := Tiles.value_index(tile) if tile != "" else -1
		var rank := Tiles.rank(tile) if tile != "" else 0
		var seen_tile := float(seen.get(tile, 0)) if tile != "" else 0.0
		var opp_disc_tile := other_discard[idx] if idx >= 0 else 0.0
		var own_tile_cnt := float(own_counts[idx]) if idx >= 0 else 0.0

		# 8..12: tile identity/shape
		fv[8] = 1.0 if (rank == 1 or rank == 9) else 0.0
		fv[9] = 1.0 if (rank >= 4 and rank <= 6) else 0.0
		fv[10] = 1.0 if tile == "tiao1" else 0.0
		fv[11] = 1.0 if tile == "tong8" else 0.0
		fv[12] = clampf(own_tile_cnt / 4.0, 0.0, 1.0)

		# 13..17: hand efficiency / tenpai
		fv[13] = clampf(float(maxi(0, shanten_after)) / 6.0, 0.0, 1.0)
		fv[14] = clampf(float(base_shanten - shanten_after) / 2.0, -1.0, 1.0)
		fv[15] = clampf(float(outs) / 40.0, 0.0, 1.0)
		fv[16] = 1.0 if shanten_after <= 0 else 0.0
		fv[17] = 1.0 if (shanten_after <= 0 and base_shanten <= 0) else 0.0

		# 18..20: Anshun chicken / pattern value
		fv[18] = clampf(chicken_ev_delta / 16.0, -1.0, 1.0)
		fv[19] = clampf(pattern_pot / 20.0, 0.0, 1.0)
		fv[20] = live_charge

		# 21..23: defense / deal-in risk
		fv[21] = clampf(seen_tile / 4.0, 0.0, 1.0)
		fv[22] = opp_disc_tile
		fv[23] = clampf(threat_score, 0.0, 1.0)

		candidates.append({
			"action": action,
			"tile_id": int(rc.tile_id),
			"tile": tile,
			"features": fv,
			"meta": {
				"shanten_before": base_shanten,
				"shanten_after": shanten_after,
				"outs": outs,
				"chicken_ev_delta": chicken_ev_delta,
				"pattern_potential": pattern_pot,
				"live_charge": live_charge > 0.5,
				"seen_count": int(seen_tile),
				"discarded_by_others": opp_disc_tile > 0.5,
				"threat": threat_score,
			},
		})

	return {"state": state, "candidates": candidates}


static func _effective_outs(hand: Array, melds: Array, distance: int, seen: Dictionary) -> int:
	if distance < 0:
		return 0
	var outs := 0
	for draw in Tiles.all_values():
		var left := maxi(0, 4 - int(seen.get(draw, 0)))
		if left <= 0:
			continue
		var trial := hand.duplicate()
		trial.append(draw)
		if distance == 0:
			var pattern := RuleEngine.analyze(trial, melds, draw)
			if pattern.win:
				outs += left
		elif Shanten.shanten(trial, melds) < distance:
			outs += left
	return outs
