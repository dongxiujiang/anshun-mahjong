extends RefCounted
## 职业级 AI 公开局面与跨牌共享动作特征提取器（230 维状态 + 36 维动作；零暗牌/牌墙泄露，线程安全）。

const Tiles := preload("res://src/anshun/scoring/Tiles.gd")
const Shanten := preload("res://src/anshun/scoring/Shanten.gd")
const RuleEngine := preload("res://src/anshun/scoring/RuleEngine.gd")
const Observation := preload("res://src/ai/AiObservation.gd")
const ValueModel := preload("res://src/ai/AiValueModel.gd")
const OpponentModel := preload("res://src/ai/AiOpponentModel.gd")
const CFG := preload("res://src/anshun/scoring/RulesConfig.gd")

const STATE_DIM := 230
const ACTION_DIM_V2 := 36
const ACTION_DIM_V3 := 44
const ACTION_DIM := ACTION_DIM_V2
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


static func action_dim(version: int) -> int:
	return ACTION_DIM_V3 if version == 3 else ACTION_DIM_V2


static func extract(view: Dictionary, version: int = 2) -> Dictionary:
	var observation := Observation.new(view)
	var seat := observation.viewer_seat
	if seat < 0 or seat >= observation.players.size():
		return {"state": PackedFloat32Array(), "candidates": []}

	var own_player: Dictionary = observation.players[seat]
	var own_hand: Array = own_player.concealed
	var own_melds: Array = own_player.melds
	var own_counts := Tiles.hand_to_counts_array(own_hand)
	var use_v3 := version == 3
	var feature_dim := action_dim(version)

	var seen := {}
	var seen_arr := PackedFloat32Array()
	seen_arr.resize(TILE_COUNT)
	var seen_int := PackedInt32Array()
	seen_int.resize(TILE_COUNT)
	var other_discard := PackedFloat32Array()
	other_discard.resize(TILE_COUNT)
	var recent_discard := PackedFloat32Array()
	recent_discard.resize(TILE_COUNT)

	var max_opp_ready := 0.0
	var opp_ready_count := 0.0
	var max_opp_melds := 0.0
	var any_opp_ready := false

	# Per-opponent public stats and discard sets (indexed 0..3 by physical seat)
	var opp_tenpai_prob := [0.0, 0.0, 0.0, 0.0]
	var opp_disc_sets := [{}, {}, {}, {}]
	var opp_profiles := {}
	var exposed_suits := [[], [], [], []]

	for p in observation.players:
		var p_seat := int(p.seat)
		var is_own := p_seat == seat
		var discards: Array = p.discards
		var suit_disc := {"wan": 0, "tiao": 0, "tong": 0}
		var vis_chickens := 0
		for t in discards:
			var tile_str := str(t)
			seen[tile_str] = int(seen.get(tile_str, 0)) + 1
			if not is_own:
				other_discard[Tiles.value_index(tile_str)] = 1.0
				opp_disc_sets[p_seat][tile_str] = true
				suit_disc[Tiles.suit(tile_str)] = int(suit_disc.get(Tiles.suit(tile_str), 0)) + 1
				if Tiles.is_chicken(tile_str):
					vis_chickens += 1

		if not is_own and not discards.is_empty():
			var last_idx := Tiles.value_index(str(discards[discards.size() - 1]))
			recent_discard[last_idx] = minf(1.0, recent_discard[last_idx] + 0.5)
			if discards.size() >= 2:
				var prev_idx := Tiles.value_index(str(discards[discards.size() - 2]))
				recent_discard[prev_idx] = minf(1.0, recent_discard[prev_idx] + 0.25)

		var ckongs := 0
		var meld_suits := {"wan": 0, "tiao": 0, "tong": 0}
		var exposed := [0, 0, 0] if use_v3 and not is_own else []
		for meld in p.melds:
			var kind_str := str(meld.get("kind", ""))
			if bool(meld.get("concealed", false)):
				ckongs += 1
			var m_tile := str(meld.get("tile", "hidden0"))
			if m_tile != "hidden0" and m_tile != "":
				var cnt := 3 if kind_str == "pung" else 4
				seen[m_tile] = int(seen.get(m_tile, 0)) + cnt
				if not is_own:
					meld_suits[Tiles.suit(m_tile)] = int(meld_suits.get(Tiles.suit(m_tile), 0)) + cnt
					if use_v3 and not bool(meld.get("concealed", false)):
						exposed[Tiles.value_index(m_tile) / 9] += 1
					if Tiles.is_chicken(m_tile):
						vis_chickens += cnt

		if not is_own:
			if use_v3:
				exposed_suits[p_seat] = exposed
			var is_r := bool(p.ready)
			if is_r:
				max_opp_ready = 1.0
				opp_ready_count += 1.0
				any_opp_ready = true
			max_opp_melds = maxf(max_opp_melds, float(p.melds.size()))
			var melds_n := float(p.melds.size())
			var d_n := float(discards.size())
			var tp := 1.0 if (is_r or p.melds.size() >= 4) else clampf(0.025 + 0.026 * float(p.discard_count) + 0.11 * melds_n, 0.025, 0.85)
			opp_tenpai_prob[p_seat] = tp
			var dom_meld := 0.0
			var total_m_tiles := float(meld_suits.wan + meld_suits.tiao + meld_suits.tong)
			if total_m_tiles > 0.0:
				dom_meld = float(maxi(meld_suits.wan, maxi(meld_suits.tiao, meld_suits.tong))) / total_m_tiles
			opp_profiles[p_seat] = [
				1.0 if is_r else 0.0,
				clampf(melds_n / 4.0, 0.0, 1.0),
				clampf(float(ckongs) / 4.0, 0.0, 1.0),
				clampf(d_n / 18.0, 0.0, 1.0),
				float(suit_disc.wan) / maxf(1.0, d_n),
				float(suit_disc.tiao) / maxf(1.0, d_n),
				float(suit_disc.tong) / maxf(1.0, d_n),
				dom_meld,
				clampf(float(vis_chickens) / 8.0, 0.0, 1.0),
			]

	for t in own_hand:
		var tile_str := str(t)
		seen[tile_str] = int(seen.get(tile_str, 0)) + 1

	var last_disc_tile := str(observation.last_discard.get("tile", ""))
	if last_disc_tile != "" and last_disc_tile != "hidden0":
		var li := Tiles.value_index(last_disc_tile)
		recent_discard[li] = minf(1.0, recent_discard[li] + 0.5)

	var resp_tile := str(observation.choices.get("value", ""))
	if str(view.get("phase", "")) == "response" and resp_tile != "":
		var src_seat := int(observation.choices.get("source", -1))
		if src_seat != seat and src_seat in range(4):
			other_discard[Tiles.value_index(resp_tile)] = 1.0
			opp_disc_sets[src_seat][resp_tile] = true
			recent_discard[Tiles.value_index(resp_tile)] = minf(1.0, recent_discard[Tiles.value_index(resp_tile)] + 0.5)

	var unseen := 0
	for i in TILE_COUNT:
		var c := mini(4, int(seen.get(Tiles.from_index(i), 0)))
		seen_int[i] = c
		seen_arr[i] = float(c) / 4.0
		if use_v3:
			unseen += 4 - c

	# Compute threat_safe, safe_vs_all_ready, suji_safe, kabe_safe, wait_danger per tile 0..26
	var threat_safe := PackedFloat32Array()
	threat_safe.resize(TILE_COUNT)
	var ready_safe := PackedFloat32Array()
	ready_safe.resize(TILE_COUNT)
	var suji_safe := PackedFloat32Array()
	suji_safe.resize(TILE_COUNT)
	var kabe_safe := PackedFloat32Array()
	kabe_safe.resize(TILE_COUNT)
	var wait_danger := PackedFloat32Array()
	wait_danger.resize(TILE_COUNT)

	var sum_tp := 0.0
	for k in range(1, 4):
		var os := (seat + k) % 4
		sum_tp += float(opp_tenpai_prob[os])

	var coef: Array = OpponentModel.WAIT_COEF
	var wall_rem := float(observation.wall_remaining)
	var opp_bases := [0.0, 0.0, 0.0, 0.0]
	for k in range(1, 4):
		var os := (seat + k) % 4
		var op: Dictionary = observation.players[os]
		opp_bases[os] = float(coef[0]) + float(coef[30]) * float(op.discards.size()) / 20.0 + float(coef[31]) * float(op.melds.size()) / 4.0 + float(coef[32]) * wall_rem / 55.0

	for i in TILE_COUNT:
		var t_str := Tiles.from_index(i)
		var suit_str := Tiles.suit(t_str)
		var rank_i := Tiles.rank(t_str)

		# Genbutsu weighted by opponent tenpai probability + strict ready safety
		var ts_num := 0.0
		var all_r_safe := true
		for k in range(1, 4):
			var os := (seat + k) % 4
			var op_disc: Dictionary = opp_disc_sets[os]
			var is_genbutsu := op_disc.has(t_str)
			if is_genbutsu:
				ts_num += float(opp_tenpai_prob[os])
			elif bool(observation.players[os].ready):
				all_r_safe = false
		threat_safe[i] = ts_num / maxf(0.05, sum_tp)
		ready_safe[i] = 1.0 if all_r_safe else 0.0

		# Suji safety weighted across threatened opponents (+3 / -3 in same suit)
		var sj_score := 0.0
		var check_low := rank_i - 3 >= 1
		var check_high := rank_i + 3 <= 9
		var low_t := Tiles.val(suit_str, rank_i - 3) if check_low else ""
		var high_t := Tiles.val(suit_str, rank_i + 3) if check_high else ""
		for k in range(1, 4):
			var os := (seat + k) % 4
			var op_disc: Dictionary = opp_disc_sets[os]
			var hit := 0.0
			if rank_i <= 3:
				hit = 1.0 if op_disc.has(high_t) else 0.0
			elif rank_i >= 7:
				hit = 1.0 if op_disc.has(low_t) else 0.0
			else:
				hit = (0.5 if op_disc.has(low_t) else 0.0) + (0.5 if op_disc.has(high_t) else 0.0)
			sj_score += float(opp_tenpai_prob[os]) * hit
		suji_safe[i] = sj_score / maxf(0.05, sum_tp)

		# Kabe (wall dead-sequence block): 4-seen adjacent tiles prevent sequence waits
		var kb := 0.0
		if rank_i == 1 or rank_i == 9:
			var adj := 2 if rank_i == 1 else 8
			if seen_int[Tiles.value_index(Tiles.val(suit_str, adj))] >= 4:
				kb = 1.0
		else:
			var left_dead := rank_i - 1 >= 1 and seen_int[Tiles.value_index(Tiles.val(suit_str, rank_i - 1))] >= 4
			var right_dead := rank_i + 1 <= 9 and seen_int[Tiles.value_index(Tiles.val(suit_str, rank_i + 1))] >= 4
			kb = (0.5 if left_dead else 0.0) + (0.5 if right_dead else 0.0)
		kabe_safe[i] = kb

		# Calibrated wait-model danger (pure O(27*3) analytic prior)
		var danger := 0.0
		var vis := float(seen_int[i])
		for k in range(1, 4):
			var os := (seat + k) % 4
			if opp_disc_sets[os].has(t_str):
				continue
			var op_d_cnt := float(observation.players[os].discards.size())
			var logit: float = float(opp_bases[os]) + float(coef[1 + i]) + float(coef[28]) * vis / 4.0 + float(coef[29]) * op_d_cnt / 4.0
			var pw := clampf(1.0 / (1.0 + exp(-logit)), 0.002, 0.65)
			danger += float(opp_tenpai_prob[os]) * pw
		wait_danger[i] = clampf(danger, 0.0, 1.0)

	# Build 230-dim state vector
	var state := PackedFloat32Array()
	state.resize(STATE_DIM)

	# 0..26 own concealed / 4, 27..53 own melds / 4
	for i in TILE_COUNT:
		state[i] = float(own_counts[i]) / 4.0
	for meld in own_melds:
		var m_tile := str(meld.get("tile", ""))
		if m_tile != "" and m_tile != "hidden0":
			var midx := 27 + Tiles.value_index(m_tile)
			var mcnt := 3 if str(meld.get("kind", "")) == "pung" else 4
			state[midx] = minf(1.0, state[midx] + float(mcnt) / 4.0)

	# 54..80 seen, 81..107 other_discard, 108..134 recent_discard, 135..161 threat_safe, 162..188 suji_kabe
	for i in TILE_COUNT:
		state[54 + i] = seen_arr[i]
		state[81 + i] = other_discard[i]
		state[108 + i] = recent_discard[i]
		state[135 + i] = threat_safe[i]
		state[162 + i] = 0.5 * suji_safe[i] + 0.5 * kabe_safe[i]

	# 189..215 per-opponent profiles (relative seats +1, +2, +3; 9 floats each)
	var p_off := 189
	for k in range(1, 4):
		var os := (seat + k) % 4
		var vec: Array = opp_profiles.get(os, [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
		for vi in 9:
			state[p_off + vi] = float(vec[vi])
		p_off += 9

	# 216..229 global Anshun scalars (14 floats)
	var charge_tiao1: Dictionary = observation.charge_chickens.get("tiao1", {})
	var charge_tong8: Dictionary = observation.charge_chickens.get("tong8", {})
	state[216] = clampf(wall_rem / 55.0, 0.0, 1.0)
	state[217] = 1.0 if bool(own_player.ready) else 0.0
	state[218] = minf(1.0, float(own_melds.size()) / 4.0)
	state[219] = 1.0 if int(charge_tiao1.get("owner", -1)) == seat else 0.0
	state[220] = 1.0 if (charge_tiao1.has("owner") and int(charge_tiao1.get("owner", -1)) != seat) else 0.0
	state[221] = 1.0 if int(charge_tong8.get("owner", -1)) == seat else 0.0
	state[222] = 1.0 if (charge_tong8.has("owner") and int(charge_tong8.get("owner", -1)) != seat) else 0.0
	state[223] = max_opp_ready
	state[224] = clampf(opp_ready_count / 3.0, 0.0, 1.0)
	state[225] = clampf(max_opp_melds / 4.0, 0.0, 1.0)
	state[226] = clampf(float(own_player.discard_count) / 18.0, 0.0, 1.0)
	state[227] = 1.0 if str(view.get("phase", "")) == "response" else 0.0
	state[228] = 1.0 if str(observation.draw_kind) != "none" else 0.0
	state[229] = clampf(float(observation.chicken_multiplier) / 4.0, 0.0, 1.0)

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

	var base_chickens := _count_own_chickens(own_player, own_hand, own_melds)
	var wall_factor := 1.0 - clampf(wall_rem / 55.0, 0.0, 1.0)
	var mult_norm := state[229]

	var candidates: Array = []
	var sequences := PackedInt32Array()
	var shape_before := PackedFloat64Array()
	var shape_after := {}
	if use_v3:
		for first in [0, 9, 18]:
			sequences.append(_sequence_count(own_counts, first))
			shape_before.append(_shape_score(own_counts, first))
	for rc in raw_candidates:
		var action := str(rc.action)
		var tile := str(rc.tile)
		var shanten_after := base_shanten
		var outs := 0
		var chicken_ev_delta := 0.0
		var pattern_pot := 0.0
		var live_charge := 0.0
		var ron_allowed := 0.0
		var pair_cnt := 0
		var flush_ratio := 0.0
		var own_chicks := float(base_chickens)
		var kong_rob_risk := 0.0

		if action in ["discard", "ready"]:
			var declared := (action == "ready") or bool(own_player.ready)
			var cache_key := tile + ("|R" if declared else "|N")
			if not shape_cache.has(cache_key):
				var after := own_hand.duplicate()
				after.erase(tile)
				var dist := Shanten.shanten(after, own_melds)
				var info := _hand_tactics(after, own_melds, dist, seen, declared, any_opp_ready)
				info["pot"] = ValueModel.potential_pattern(after, own_melds)
				shape_cache[cache_key] = info
			var cached: Dictionary = shape_cache[cache_key]
			shanten_after = int(cached.dist)
			outs = int(cached.outs)
			pattern_pot = float(cached.pot)
			ron_allowed = float(cached.ron_allowed)
			pair_cnt = int(cached.pairs)
			flush_ratio = float(cached.flush_ratio)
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
			var best_info := {"dist": 8, "outs": 0, "pot": 0.0, "ron_allowed": 0.0, "pairs": 0, "flush_ratio": 0.0}
			for d_tile in Tiles.to_counts(after_p):
				var rem := after_p.duplicate()
				rem.erase(d_tile)
				var dist_p := Shanten.shanten(rem, melds_p)
				var info_p := _hand_tactics(rem, melds_p, dist_p, seen, false, any_opp_ready)
				if dist_p < int(best_info.dist) or (dist_p == int(best_info.dist) and int(info_p.outs) > int(best_info.outs)):
					info_p["pot"] = ValueModel.potential_pattern(rem, melds_p)
					best_info = info_p
			shanten_after = int(best_info.dist)
			outs = int(best_info.outs)
			pattern_pot = float(best_info.pot)
			ron_allowed = float(best_info.ron_allowed)
			pair_cnt = int(best_info.pairs)
			flush_ratio = float(best_info.flush_ratio)
			if Tiles.is_chicken(tile):
				own_chicks += 1.0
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
			var info_k := _hand_tactics(after_k, melds_k, shanten_after, seen, bool(own_player.ready), any_opp_ready)
			outs = int(info_k.outs)
			pattern_pot = ValueModel.potential_pattern(after_k, melds_k)
			ron_allowed = float(info_k.ron_allowed)
			pair_cnt = int(info_k.pairs)
			flush_ratio = float(info_k.flush_ratio)
			if Tiles.is_chicken(tile) and action == "kong":
				own_chicks += 1.0
			chicken_ev_delta = 8.0 if Tiles.is_chicken(tile) else 4.0
			if action == "add_kong":
				var ki := Tiles.value_index(tile)
				kong_rob_risk = wait_danger[ki] * maxf(threat_score, 0.35)
		elif action == "pass":
			shanten_after = base_shanten
			var info_pass := _hand_tactics(own_hand, own_melds, shanten_after, seen, bool(own_player.ready), any_opp_ready)
			outs = int(info_pass.outs)
			pattern_pot = ValueModel.potential_pattern(own_hand, own_melds)
			ron_allowed = float(info_pass.ron_allowed)
			pair_cnt = int(info_pass.pairs)
			flush_ratio = float(info_pass.flush_ratio)
		elif action in ["win", "self_win"]:
			shanten_after = -1
			outs = 40
			pattern_pot = 24.0
			ron_allowed = 1.0

		var fv := PackedFloat32Array()
		fv.resize(feature_dim)
		fv[int(ACTION_TYPE_SLOT.get(action, 6))] = 1.0

		var idx := Tiles.value_index(tile) if tile != "" else -1
		var rank := Tiles.rank(tile) if tile != "" else 0
		var seen_tile := float(seen.get(tile, 0)) if tile != "" else 0.0
		var opp_disc_tile := other_discard[idx] if idx >= 0 else 0.0
		var own_tile_cnt := float(own_counts[idx]) if idx >= 0 else 0.0

		# 8..23 (compatible slots with v1)
		fv[8] = 1.0 if (rank == 1 or rank == 9) else 0.0
		fv[9] = 1.0 if (rank >= 4 and rank <= 6) else 0.0
		fv[10] = 1.0 if tile == "tiao1" else 0.0
		fv[11] = 1.0 if tile == "tong8" else 0.0
		fv[12] = clampf(own_tile_cnt / 4.0, 0.0, 1.0)

		fv[13] = clampf(float(maxi(0, shanten_after)) / 6.0, 0.0, 1.0)
		fv[14] = clampf(float(base_shanten - shanten_after) / 2.0, -1.0, 1.0)
		fv[15] = clampf(float(outs) / 40.0, 0.0, 1.0)
		fv[16] = 1.0 if shanten_after <= 0 else 0.0
		fv[17] = 1.0 if (shanten_after <= 0 and base_shanten <= 0) else 0.0

		fv[18] = clampf(chicken_ev_delta / 16.0, -1.0, 1.0)
		fv[19] = clampf(pattern_pot / 20.0, 0.0, 1.0)
		fv[20] = live_charge

		fv[21] = clampf(seen_tile / 4.0, 0.0, 1.0)
		fv[22] = opp_disc_tile
		fv[23] = clampf(threat_score, 0.0, 1.0)

		# 24..35 (12 pro defense/tactical signals)
		var is_discard_like := action in ["discard", "ready"]
		var r_safe_v := ready_safe[idx] if (idx >= 0 and is_discard_like) else 1.0
		var t_safe_v := threat_safe[idx] if (idx >= 0 and is_discard_like) else 0.0
		var s_safe_v := suji_safe[idx] if (idx >= 0 and is_discard_like) else 0.0
		var k_safe_v := kabe_safe[idx] if (idx >= 0 and is_discard_like) else 0.0
		var w_danger_v := wait_danger[idx] if (idx >= 0 and is_discard_like) else 0.0

		fv[24] = r_safe_v
		fv[25] = t_safe_v
		fv[26] = s_safe_v
		fv[27] = k_safe_v
		fv[28] = w_danger_v
		fv[29] = ron_allowed
		fv[30] = clampf(own_chicks / 8.0, 0.0, 1.0)
		fv[31] = clampf(float(pair_cnt) / 7.0, 0.0, 1.0)
		fv[32] = clampf(flush_ratio, 0.0, 1.0)
		fv[33] = wall_factor * clampf(float(maxi(0, shanten_after)) / 4.0, 0.0, 1.0)
		fv[34] = kong_rob_risk
		fv[35] = mult_norm
		if use_v3 and idx >= 0:
			var removed := 1 if is_discard_like or action == "add_kong" else 0
			if action in ["pong", "kong", "concealed_kong"]:
				removed = 2 if action == "pong" else (3 if action == "kong" else 4)
			if removed > 0:
				var suit := idx / 9
				own_counts[idx] -= removed
				fv[36] = float(_sequence_count(own_counts, suit * 9) < sequences[suit])
				own_counts[idx] += removed
			if is_discard_like:
				var copies := int(own_counts[idx]) - 1
				var adjacent := _neighbor_count(own_counts, idx, 1) + _neighbor_count(own_counts, idx, -1)
				var gap := _neighbor_count(own_counts, idx, 2) + _neighbor_count(own_counts, idx, -2)
				fv[37] = (1.0 if rank in [1, 9] else (0.8 if rank in [2, 8] else 0.6)) if copies + adjacent + gap == 0 else 0.0
				fv[38] = float(3 * copies + 2 * adjacent + gap) / 33.0
				if not shape_after.has(tile):
					own_counts[idx] -= 1
					# Only the discarded suit can change relative to other candidates.
					shape_after[tile] = _shape_score(own_counts, idx / 9 * 9) - shape_before[idx / 9]
					own_counts[idx] += 1
				fv[42] = _flush_danger(tile, idx, seen_int[idx], seat, exposed_suits, opp_profiles, opp_disc_sets, opp_tenpai_prob)
				if live_charge > 0.5:
					fv[43] = _charge_ev(tile, shanten_after, outs, wall_rem, unseen, seen_int, sum_tp)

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
				"safe_vs_all_ready": r_safe_v > 0.5,
				"wait_model_danger": w_danger_v,
				"ron_allowed_after": ron_allowed > 0.5,
			},
		})

	if use_v3:
		_set_discard_relative_features(candidates, shape_after)
	return {"state": state, "candidates": candidates}


static func _sequence_count(counts: Array, first: int) -> int:
	# Any later sequence that overlaps the leftmost available one can be exchanged for it.
	var total := 0
	var previous := 0
	var older := 0
	for i in range(first, first + 7):
		var here := mini(int(counts[i]) - previous - older, mini(int(counts[i + 1]) - previous, int(counts[i + 2])))
		total += here
		older = previous
		previous = here
	return total


static func _neighbor_count(counts: Array, idx: int, offset: int) -> int:
	var rank := idx % 9 + offset
	return int(counts[idx + offset]) if rank >= 0 and rank < 9 else 0


static func _shape_score(counts: Array, first: int) -> float:
	var score := 0.0
	for idx in range(first, first + 9):
		if int(counts[idx]) == 0:
			continue
		var adjacent := _neighbor_count(counts, idx, 1)
		var gap := _neighbor_count(counts, idx, 2)
		var rank := idx % 9
		if adjacent > 0:
			score += 0.5 if rank in [0, 7] else 1.0
		if gap > 0:
			score += 0.4
		if int(counts[idx]) > 1:
			score += 0.25 * (int(counts[idx]) / 2)
		var links := int(adjacent > 0) + int(gap > 0) + int(_neighbor_count(counts, idx, -1) > 0) + int(_neighbor_count(counts, idx, -2) > 0)
		score += 0.25 * maxi(0, links - 1)
		if links == 0 and int(counts[idx]) == 1:
			score -= 0.5
	return score


static func _set_discard_relative_features(candidates: Array, shape_after: Dictionary) -> void:
	var groups := {}
	for action in ["discard", "ready"]:
		for c in candidates:
			if c.action != action or not shape_after.has(c.tile):
				continue
			var s: int = c.meta.shanten_after
			var outs: int = c.meta.outs
			if not groups.has(s):
				groups[s] = [outs, outs, 0.0, 0]
			var group: Array = groups[s]
			group[0] = mini(group[0], outs)
			group[1] = maxi(group[1], outs)
			group[2] += shape_after[c.tile]
			group[3] += 1
		if not groups.is_empty():
			break
	if groups.is_empty():
		return
	var best: int = groups.keys().min()
	for i in candidates.size():
		var c: Dictionary = candidates[i]
		if c.action not in ["discard", "ready"] or not shape_after.has(c.tile):
			continue
		var fv: PackedFloat32Array = c.features
		var s: int = c.meta.shanten_after
		fv[39] = -0.5 if s > best else 0.0
		fv[40] = float(s > best)
		if groups.has(s):
			var group: Array = groups[s]
			if s == best:
				fv[39] = clampf(float(c.meta.outs - group[0]) / maxf(1.0, group[1] - group[0]), 0.0, 1.0)
			fv[41] = clampf((float(shape_after[c.tile]) - group[2] / group[3]) / 3.0, -1.0, 1.0)
		candidates[i].features = fv


static func _flush_danger(tile: String, idx: int, visible: int, seat: int, suits: Array, profiles: Dictionary, discards: Array, tenpai: Array) -> float:
	var danger := 0.0
	var suit := idx / 9
	for offset in range(1, 4):
		var other := (seat + offset) % 4
		var exposed: Array = suits[other]
		var n := int(exposed[0]) + int(exposed[1]) + int(exposed[2])
		var profile: Array = profiles[other]
		if n < 2 and profile[0] == 0.0:
			continue
		var concentration := float(exposed[suit]) / maxf(1.0, n)
		var void_discards := clampf(1.0 - 3.0 * float(profile[4 + suit]), 0.0, 1.0) * minf(1.0, 3.0 * profile[3])
		var flush := 0.6 * concentration * concentration + 0.25 * void_discards
		var pung := (0.15 if n == 2 else (0.30 if n >= 3 else 0.0)) * clampf((4.0 - visible) / 2.0, 0.0, 1.0)
		var live_wait := 0.45 + 0.55 * clampf((4.0 - visible) / 3.0, 0.0, 1.0)
		# A prior discard is evidence of safety, not a permanent restriction on ron.
		var safety := 0.15 if discards[other].has(tile) else 1.0
		danger = maxf(danger, float(tenpai[other]) * (flush * live_wait + pung) * safety)
	return clampf(danger, 0.0, 1.0)


static func _charge_ev(tile: String, shanten: int, outs: int, wall: float, unseen: int, seen: PackedInt32Array, opp_called: float) -> float:
	var draws := ceili(wall / 4.0)
	var p_called := 1.0 if shanten <= 0 else 0.0
	if shanten > 0 and draws >= shanten and outs > 0:
		# Binomial tail for at least shanten improvements using the current public outs.
		var p := clampf(float(outs) / maxf(1.0, unseen), 0.0, 0.95)
		var mass := pow(1.0 - p, draws)
		p_called = 1.0 - mass
		for k in range(1, shanten):
			mass *= (draws - k + 1) * p / (k * (1.0 - p))
			p_called -= mass
	var p_draw := pow(1.0 - 0.08 * opp_called, draws)
	var flip_outs := 0
	for related in Tiles.flip_related(tile):
		flip_outs += 4 - seen[Tiles.value_index(related)]
	var flip_factor := 1.0 + float(flip_outs) / maxf(1.0, unseen) * (CFG.SCORE_FLIP_DOUBLE - 1.0)
	var gain := CFG.SCORE_CHARGE_CHICKEN * (p_draw * (3.0 - opp_called) + (1.0 - p_draw) * 3.0 * flip_factor)
	var loss := CFG.SCORE_CHARGE_CHICKEN * opp_called * (p_draw + (1.0 - p_draw) * flip_factor)
	return clampf((p_called * gain - (1.0 - p_called) * loss) / (3.0 * CFG.SCORE_CHARGE_CHICKEN * CFG.SCORE_FLIP_DOUBLE), -1.0, 1.0)


static func _count_own_chickens(own_player: Dictionary, own_hand: Array, own_melds: Array) -> int:
	var n := 0
	for t in own_hand:
		if Tiles.is_chicken(str(t)):
			n += 1
	for d in own_player.discards:
		if Tiles.is_chicken(str(d)):
			n += 1
	for m in own_melds:
		var mt := str(m.get("tile", ""))
		if Tiles.is_chicken(mt):
			n += 3 if str(m.get("kind", "")) == "pung" else 4
	return n


static func _hand_tactics(hand: Array, melds: Array, distance: int, seen: Dictionary, declared_ready: bool, any_opp_ready: bool) -> Dictionary:
	var counts := Tiles.to_counts(hand)
	var pairs := 0
	var suits := {"wan": 0, "tiao": 0, "tong": 0}
	for t in counts:
		pairs += int(counts[t]) / 2
	for t in hand:
		var s := Tiles.suit(str(t))
		suits[s] = int(suits.get(s, 0)) + 1
	for m in melds:
		var s := Tiles.suit(str(m.get("tile", "")))
		if s != "":
			suits[s] = int(suits.get(s, 0)) + 3
	var max_suit := maxi(suits.wan, maxi(suits.tiao, suits.tong))
	var total_t := maxi(1, hand.size() + 3 * melds.size())
	var flush_ratio := float(max_suit) / float(total_t)

	var outs := 0
	var ron_allowed := 1.0 if (distance == 0 and (declared_ready or any_opp_ready or ValueModel.has_self_kong(melds))) else 0.0
	if distance >= 0:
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
					if ron_allowed < 0.5 and ValueModel.allows_ron(pattern, melds, declared_ready):
						ron_allowed = 1.0
			elif Shanten.shanten(trial, melds) < distance:
				outs += left
	return {
		"dist": distance,
		"outs": outs,
		"ron_allowed": ron_allowed,
		"pairs": pairs,
		"flush_ratio": flush_ratio,
	}
