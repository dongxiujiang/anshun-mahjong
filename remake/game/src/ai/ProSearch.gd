extends RefCounted
## 职业级 AI 纯公开信息零倒挂残差精排器（2-Ply 安顺捉鸡 Expectimax + 战术安全守卫）。
## 严格仅读取脱敏后的公开视角 snapshot（零暗牌/零牌墙泄露、确定性、线程安全）。

const Tiles := preload("res://src/anshun/scoring/Tiles.gd")
const Shanten := preload("res://src/anshun/scoring/Shanten.gd")
const RuleEngine := preload("res://src/anshun/scoring/RuleEngine.gd")
const CFG := preload("res://src/anshun/scoring/RulesConfig.gd")
const Observation := preload("res://src/ai/AiObservation.gd")
const ValueModel := preload("res://src/ai/AiValueModel.gd")
const MasterPolicy := preload("res://src/ai/MasterPolicy.gd")

const DEFAULT_CFG := {
	"w_logit": 0.25,
	"w_tenpai": 1.60,
	"w_s1": 1.40,
	"w_risk": 1.0,
	"w_guard": 1.50,
	"w_ready_scale": 1.0,
}


static func evaluate(view: Dictionary, pol: MasterPolicy, cfg: Dictionary = {}) -> Dictionary:
	var eval := pol.evaluate(view)
	return refine(view, eval, cfg)


static func decide(
	view: Dictionary,
	pol: MasterPolicy,
	explore: bool = false,
	temperature: float = 1.0,
	rng: RandomNumberGenerator = null,
	cfg: Dictionary = {}
) -> Dictionary:
	var prompt_id := int(view.get("choices", {}).get("prompt_id", -1))
	var eval := evaluate(view, pol, cfg)
	var ranked: Array = eval.get("ranked", [])
	if ranked.is_empty():
		return {}
	for item in ranked:
		if str(item.action) in ["self_win", "win"]:
			return {"action": item.action, "tile_id": item.tile_id, "prompt_id": prompt_id, "eval": eval}
	var chosen: Dictionary = ranked[0]
	if explore and ranked.size() > 1 and rng != null:
		var temp := maxf(0.05, temperature)
		var max_l := float(ranked[0].logit)
		var probs := PackedFloat64Array()
		probs.resize(ranked.size())
		var total := 0.0
		for i in ranked.size():
			var p := exp(clampf((float(ranked[i].logit) - max_l) / temp, -40.0, 0.0))
			probs[i] = p
			total += p
		var draw := rng.randf() * total
		for i in ranked.size():
			draw -= probs[i]
			if draw <= 0.0:
				chosen = ranked[i]
				break
	return {
		"action": chosen.action,
		"tile_id": chosen.tile_id,
		"prompt_id": prompt_id,
		"eval": eval,
		"chosen": chosen,
	}


static func refine(view: Dictionary, neural_eval: Dictionary, cfg: Dictionary = {}) -> Dictionary:
	var ranked_in: Array = neural_eval.get("ranked", [])
	if ranked_in.size() <= 1:
		return neural_eval
	for item in ranked_in:
		if str(item.action) in ["self_win", "win"]:
			return neural_eval

	var eff := DEFAULT_CFG
	if not cfg.is_empty():
		eff = DEFAULT_CFG.duplicate()
		for k in cfg:
			eff[k] = cfg[k]

	var w_logit := maxf(0.05, float(eff.w_logit))
	var w_tenpai := float(eff.w_tenpai)
	var w_s1 := float(eff.w_s1)
	var w_risk := float(eff.w_risk)
	var w_guard := float(eff.w_guard)
	var w_ready_scale := float(eff.w_ready_scale)

	var obs := Observation.new(view)
	var seat := obs.viewer_seat
	if seat < 0 or seat >= obs.players.size():
		return neural_eval
	var own_player: Dictionary = obs.players[seat]
	var own_hand: Array = own_player.concealed
	var own_melds: Array = own_player.melds

	var seen := _build_seen(obs)
	var total_seen := 0
	for t in seen:
		total_seen += int(seen[t])
	var unseen_total := maxi(1, 108 - total_seen)
	var wall_rem := int(view.get("wall_remaining", 30))
	var turns_left := maxf(1.0, float(wall_rem) / 4.0)
	var mult := float(clampi(int(obs.chicken_multiplier), 1, CFG.MAX_CHICKEN_MULTIPLIER))
	var is_post_kong_turn := (str(view.get("draw_kind", "none")) == "kong")

	var opp_ready_cnt := 0
	var max_opp_melds := 0.0
	for p in obs.players:
		if int(p.seat) == seat:
			continue
		if bool(p.ready):
			opp_ready_cnt += 1
		max_opp_melds = maxf(max_opp_melds, float(p.melds.size()))
	var any_opp_ready := opp_ready_cnt > 0
	var own_chicks := _count_own_chickens(own_player, own_hand, own_melds)
	var own_has_kong := _has_kong(own_melds)
	var flips := ValueModel.flip_distribution(seen)

	var tile_vals := {}
	var meld_chick_base := 0.0
	var discard_chick_base := 0.0
	for t in Tiles.all_values():
		tile_vals[t] = ValueModel.tile_value(t, flips, 1)
	for index in own_player.discards.size():
		var dt := str(own_player.discards[index])
		if Tiles.is_chicken(dt):
			var mul_c := (CFG.SCORE_CHARGE_CHICKEN / CFG.SCORE_CALL_CHICKEN) if obs.is_charge_discard(seat, index) else 1.0
			discard_chick_base += float(tile_vals.get(dt, 0.0)) * mul_c
	for m in own_melds:
		var mt := str(m.get("tile", ""))
		if mt != "" and mt != "hidden0":
			var cnt := 3 if str(m.get("kind", "")) == "pung" else 4
			meld_chick_base += float(cnt) * float(tile_vals.get(mt, 0.0))

	var base_dry_bonus := 0.0
	if own_chicks == 0 and not own_has_kong:
		var prof0 := ValueModel.profile(obs, seat, [], [], flips)
		base_dry_bonus = float(prof0.no_chicken)

	var ctx := {
		"obs": obs,
		"seat": seat,
		"seen": seen,
		"unseen_total": unseen_total,
		"wall_rem": wall_rem,
		"turns_left": turns_left,
		"mult": mult,
		"is_post_kong_turn": is_post_kong_turn,
		"opp_ready_cnt": opp_ready_cnt,
		"any_opp_ready": any_opp_ready,
		"max_opp_melds": max_opp_melds,
		"own_chicks": own_chicks,
		"own_has_kong": own_has_kong,
		"tile_vals": tile_vals,
		"fixed_chick_base": discard_chick_base + meld_chick_base,
		"base_dry_bonus": base_dry_bonus,
		"w_risk": w_risk,
		"w_ready_scale": w_ready_scale,
		"tenpai_cache": {},
	}

	var threats := _discard_threats(obs, seat, wall_rem, tile_vals) if str(view.get("phase", "")) == "turn" else []
	ctx["discard_threats"] = threats

	var max_logit := float(ranked_in[0].logit)
	var base_pts := PackedFloat64Array()
	var scores := PackedFloat64Array()
	base_pts.resize(ranked_in.size())
	scores.resize(ranked_in.size())

	var tenpai_indices: Array[int] = []
	var tenpai_tiles := {}
	var any_tenpai := false
	var s1_indices: Array[int] = []

	for i in ranked_in.size():
		var item: Dictionary = ranked_in[i]
		var bp := (float(item.logit) - max_logit) * w_logit
		base_pts[i] = bp
		scores[i] = bp
		var act := str(item.action)
		var meta: Dictionary = item.get("meta", {})
		var dist := int(meta.get("shanten_after", 8))
		if act in ["discard", "ready"] and dist == 0:
			any_tenpai = true
			if tenpai_indices.size() < 6:
				tenpai_indices.append(i)
				tenpai_tiles[str(item.tile)] = true
			elif act == "ready" and tenpai_tiles.has(str(item.tile)):
				tenpai_indices.append(i)
		elif act == "discard" and dist == 1 and (max_logit - float(item.logit)) <= 20.0 and s1_indices.size() < 4:
			s1_indices.append(i)

	# Group 1: Exact Tenpai centered residual strictly within dist == 0
	if w_tenpai > 0.0 and tenpai_indices.size() >= 2:
		var t_evs := PackedFloat64Array()
		t_evs.resize(tenpai_indices.size())
		var t_sum := 0.0
		var t_risks := PackedFloat64Array()
		t_risks.resize(tenpai_indices.size())
		var late_risk := w_risk * 1.5 if wall_rem <= 24 and not threats.is_empty() else 0.0
		for ti in tenpai_indices.size():
			var idx: int = tenpai_indices[ti]
			var item: Dictionary = ranked_in[idx]
			var meta: Dictionary = item.get("meta", {})
			var after := own_hand.duplicate()
			after.erase(str(item.tile))
			var declared := (str(item.action) == "ready") or bool(own_player.ready)
			var ev := _tenpai_ev(after, own_melds, declared, ctx)
			t_risks[ti] = _discard_risk_cost(item, meta, ctx)
			ev -= w_risk * t_risks[ti]
			if bool(meta.get("live_charge", false)):
				ev -= 5.0 * mult
			t_evs[ti] = ev
			t_sum += ev
		var mean_t := t_sum / float(tenpai_indices.size())
		var leading_risk := t_risks[0]
		for ti in tenpai_indices.size():
			var idx: int = tenpai_indices[ti]
			scores[idx] += w_tenpai * clampf(t_evs[ti] - mean_t, -6.0, 6.0)
			if late_risk > 0.0 and leading_risk >= 3.0 * mult and t_risks[ti] <= 0.60 * leading_risk:
				var head := tenpai_indices[0]
				var allowed_loss := 3 if wall_rem <= 8 else 2
				if int(ranked_in[idx].meta.outs) + allowed_loss >= int(ranked_in[head].meta.outs):
					scores[idx] += late_risk * minf(6.0 * mult, leading_risk - t_risks[ti])

	# Group 2: Exact 2-Ply 1-shanten centered residual strictly within dist == 1 (only when no tenpai exists)
	if w_s1 > 0.0 and not any_tenpai and s1_indices.size() >= 2:
		var s_evs := PackedFloat64Array()
		s_evs.resize(s1_indices.size())
		var s_sum := 0.0
		for si in s1_indices.size():
			var idx: int = s1_indices[si]
			var item: Dictionary = ranked_in[idx]
			var meta: Dictionary = item.get("meta", {})
			var after := own_hand.duplicate()
			after.erase(str(item.tile))
			var ev := _shanten1_ev(after, own_melds, ctx)
			ev -= w_risk * _discard_risk_cost(item, meta, ctx)
			if bool(meta.get("live_charge", false)):
				ev -= 5.0 * mult
			s_evs[si] = ev
			s_sum += ev
		var mean_s := s_sum / float(s1_indices.size())
		for si in s1_indices.size():
			var idx: int = s1_indices[si]
			scores[idx] += w_s1 * clampf(s_evs[si] - mean_s, -4.0, 4.0)

	# Group 3: Surgical Anshun Tactical Safety Guards
	if w_guard > 0.0:
		for i in ranked_in.size():
			var item: Dictionary = ranked_in[i]
			var act := str(item.action)
			var tile := str(item.tile)
			var meta: Dictionary = item.get("meta", {})
			var dist := int(meta.get("shanten_after", 8))
			var fv: PackedFloat32Array = item.get("features", PackedFloat32Array())
			var eff_p := _effective_dealin_p(item, meta, fv, ctx)
			var disc_o := bool(meta.get("discarded_by_others", false))

			if is_post_kong_turn and act in ["discard", "ready"]:
				scores[i] -= minf(10.0, w_guard * eff_p * (20.0 + 4.0 * float(own_chicks)) * mult)

			if act == "add_kong":
				var kong_rob_risk := float(fv[34]) if fv.size() > 34 else 0.0
				if kong_rob_risk > 0.12:
					scores[i] -= minf(10.0, w_guard * kong_rob_risk * (24.0 + 6.0 * float(own_chicks)) * mult)

			if act in ["kong", "add_kong", "concealed_kong"] and not Tiles.is_chicken(tile):
				if own_chicks == 0 and not own_has_kong and dist <= 1 and base_dry_bonus > 0.0:
					scores[i] -= minf(6.0, w_guard * 0.35 * base_dry_bonus * mult)

			if any_opp_ready and act == "discard" and dist >= 2:
				var safe_r := bool(meta.get("safe_vs_all_ready", (float(fv[24]) > 0.5) if fv.size() > 24 else false))
				if not safe_r and not disc_o:
					scores[i] -= minf(8.0, w_guard * eff_p * 24.0 * mult)

			if act == "discard" and dist >= 1 and bool(meta.get("live_charge", false)):
				scores[i] -= w_guard * 3.0 * mult

	if str(view.get("phase", "")) == "turn" and not any_opp_ready and max_opp_melds < 3.0 and (wall_rem > 24 or max_opp_melds < 2.0):
		_guard_discards(ranked_in, scores, own_hand, own_melds, wall_rem)

	var ranked_out: Array = []
	ranked_out.resize(ranked_in.size())
	for i in ranked_in.size():
		var item: Dictionary = ranked_in[i].duplicate(false)
		var sc := float(scores[i])
		item["pro_ev"] = sc
		item["q_points"] = float(item.q_points) + (sc - float(base_pts[i]))
		item["logit"] = sc / w_logit
		ranked_out[i] = item

	ranked_out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if not is_equal_approx(float(a.pro_ev), float(b.pro_ev)):
			return float(a.pro_ev) > float(b.pro_ev)
		return int(a.candidate_index) < int(b.candidate_index)
	)

	var top_l := float(ranked_out[0].logit)
	var sum_exp := 0.0
	for item in ranked_out:
		var p := exp(clampf(float(item.logit) - top_l, -40.0, 0.0))
		item["prob"] = p
		sum_exp += p
	if sum_exp > 0.0:
		for item in ranked_out:
			item["prob"] = float(item.prob) / sum_exp

	var out := neural_eval.duplicate(false)
	out["ranked"] = ranked_out
	return out


static func _guard_discards(ranked: Array, scores: PackedFloat64Array, hand: Array, melds: Array, wall: int) -> void:
	var min_dist := 8
	var discards: Array[int] = []
	for i in ranked.size():
		if str(ranked[i].action) == "discard":
			discards.append(i)
			min_dist = mini(min_dist, int(ranked[i].meta.shanten_after))
	if discards.size() < 2:
		return

	var counts := Tiles.hand_to_counts_array(hand)
	var pairs := 0
	var suit_counts := [0, 0, 0]
	var sequences := [0, 0, 0]
	var has_isolated := false
	for i in counts.size():
		pairs += counts[i] / 2
		suit_counts[i / 9] += counts[i]
		if counts[i] == 1:
			counts[i] = 0
			has_isolated = has_isolated or not _tile_could_connect(counts, i)
			counts[i] = 1
	for meld in melds:
		var tile := Tiles.value_index(str(meld.tile))
		if tile >= 0:
			suit_counts[tile / 9] += 3
	var ordinary := (pairs < 5 or not melds.is_empty()) and int(suit_counts.max()) < 9
	if min_dist >= 2 or (min_dist == 1 and ordinary and has_isolated):
		for suit in 3:
			sequences[suit] = _sequence_count(counts, suit * 9, suit * 9 + 7)

		var keep: Array[int] = []
		for i in discards:
			if int(ranked[i].meta.shanten_after) != min_dist:
				continue
			var tile := Tiles.value_index(str(ranked[i].tile))
			var suit: int = tile / 9
			counts[tile] -= 1
			if _sequence_count(counts, suit * 9, suit * 9 + 7) == int(sequences[suit]):
				keep.append(i)
			counts[tile] += 1

		for i in discards:
			var item: Dictionary = ranked[i]
			if int(item.meta.shanten_after) != min_dist:
				continue
			var loses_sequence := not i in keep
			var live_charge := min_dist >= 2 and bool(item.meta.live_charge)
			if not live_charge and not (ordinary and has_isolated and loses_sequence):
				continue
			var best_keep := -INF
			for j in keep:
				if i == j:
					continue
				var alt: Dictionary = ranked[j]
				var outs_diff := int(alt.meta.outs) - int(item.meta.outs)
				if live_charge and (loses_sequence or (outs_diff >= 5 and float(outs_diff) >= 0.15 * int(alt.meta.outs))):
					best_keep = maxf(best_keep, scores[j])
				if not (ordinary and has_isolated and loses_sequence):
					continue
				var logit_gap := float(item.logit) - float(alt.logit)
				var tile := Tiles.value_index(str(alt.tile))
				var rank := tile % 9
				counts[tile] -= 1
				var lone: bool = counts[tile] == 0 and not _tile_could_connect(counts, tile)
				counts[tile] += 1
				var terminal_exception := wall >= 40 and lone and rank in [0, 8] and outs_diff == -1 and logit_gap <= 8.0
				var extra_risk := float(alt.get("p_dealin", 0.0)) - float(item.get("p_dealin", 0.0))
				var protects_one_away := min_dist == 1 and lone and rank in [0, 1, 7, 8] and outs_diff >= 0 and extra_risk <= 0.05
				if protects_one_away or (min_dist >= 2 and (outs_diff >= 0 or logit_gap <= 1.0 or terminal_exception)):
					best_keep = maxf(best_keep, scores[j])
			if best_keep > -INF:
				scores[i] = minf(scores[i], best_keep - 0.001)

	# Apply the distance guard after sequence demotions.
	var best_progress := -INF
	for i in discards:
		if int(ranked[i].meta.shanten_after) == min_dist:
			best_progress = maxf(best_progress, scores[i])
	for i in discards:
		if int(ranked[i].meta.shanten_after) > min_dist:
			scores[i] = minf(scores[i], best_progress - 0.001)


static func _sequence_count(counts: PackedInt32Array, first: int, end: int) -> int:
	var best := 0
	for i in range(first, end):
		if counts[i] == 0 or counts[i + 1] == 0 or counts[i + 2] == 0:
			continue
		counts[i] -= 1
		counts[i + 1] -= 1
		counts[i + 2] -= 1
		best = maxi(best, 1 + _sequence_count(counts, i, end))
		counts[i] += 1
		counts[i + 1] += 1
		counts[i + 2] += 1
	return best


static func _fast_chicken_per_payer(hand13: Array, melds: Array, ctx: Dictionary) -> float:
	var tile_vals: Dictionary = ctx.tile_vals
	var total := float(ctx.fixed_chick_base)
	for t in hand13:
		total += float(tile_vals.get(str(t), 0.0))
	if melds.size() != ctx.obs.players[int(ctx.seat)].melds.size():
		total -= _meld_chick_value(ctx.obs.players[int(ctx.seat)].melds, tile_vals)
		total += _meld_chick_value(melds, tile_vals)
	return total


static func _meld_chick_value(melds: Array, tile_vals: Dictionary) -> float:
	var v := 0.0
	for m in melds:
		var mt := str(m.get("tile", ""))
		if mt != "" and mt != "hidden0":
			var cnt := 3 if str(m.get("kind", "")) == "pung" else 4
			v += float(cnt) * float(tile_vals.get(mt, 0.0))
	return v


static func _tenpai_ev(hand13: Array, melds: Array, declared_ready: bool, ctx: Dictionary) -> float:
	var cache: Dictionary = ctx.tenpai_cache
	var sorted_h := hand13.duplicate()
	sorted_h.sort()
	var m_sig := ""
	for m in melds:
		m_sig += str(m.get("kind", "")) + ":" + str(m.get("tile", "")) + ";"
	var key := ",".join(sorted_h) + "|" + m_sig + "|" + ("R" if declared_ready else "N")
	if cache.has(key):
		return float(cache[key])

	var seen: Dictionary = ctx.seen
	var tile_vals: Dictionary = ctx.tile_vals
	var mult := float(ctx.mult)
	var opp_ready_cnt := int(ctx.opp_ready_cnt)
	var max_opp_melds := float(ctx.max_opp_melds)
	var unseen_total := int(ctx.unseen_total)
	var turns_left := float(ctx.turns_left)
	var wall_rem := int(ctx.wall_rem)

	var own_has_kong := _has_kong(melds)
	var own_has_self_kong := ValueModel.has_self_kong(melds)
	var chicken_per_payer := _fast_chicken_per_payer(hand13, melds, ctx)
	var dry_bonus := float(ctx.base_dry_bonus) if (not own_has_kong and chicken_per_payer <= 1e-4) else 0.0

	var counts := Tiles.hand_to_counts_array(hand13)
	var self_copies := 0
	var self_ev_sum := 0.0
	var ron_copies := 0
	var ron_ev_sum := 0.0

	for idx in 27:
		if not _tile_could_connect(counts, idx):
			continue
		var w := Tiles.from_index(idx)
		var rem := maxi(0, 4 - int(seen.get(w, 0)))
		if rem <= 0:
			continue
		var trial := hand13.duplicate()
		trial.append(w)
		var pat := RuleEngine.analyze(trial, melds, w)
		if not pat.win:
			continue
		var pat_pts := ValueModel.pattern_points(pat)
		var w_chick_extra := float(tile_vals.get(w, 0.0))
		var self_base := pat_pts if pat_pts > 0.0 else (CFG.SCORE_SELF_DRAW + (dry_bonus if (not own_has_kong and not Tiles.is_chicken(w)) else 0.0))
		var ready_self_add := (CFG.SCORE_READY_PATTERN if pat_pts > 0.0 else CFG.SCORE_READY) if declared_ready else 0.0
		var kill_ready_add := float(opp_ready_cnt) * ((CFG.SCORE_KILL_READY - CFG.SCORE_SELF_DRAW) if pat_pts > 0.0 else CFG.SCORE_KILL_READY)
		var self_gain := (3.0 * (self_base + ready_self_add + chicken_per_payer + w_chick_extra) + kill_ready_add) * mult
		self_copies += rem
		self_ev_sum += float(rem) * self_gain

		if ValueModel.allows_ron(pat, melds, declared_ready):
			var ron_extra := CFG.SCORE_READY if declared_ready else (CFG.SCORE_KONG_SELF_RON if (own_has_self_kong and pat_pts == 0.0) else 0.0)
			var ron_gain := (pat_pts + ron_extra + chicken_per_payer + w_chick_extra) * mult
			ron_copies += rem
			ron_ev_sum += float(rem) * ron_gain

	var ev := 0.0
	if self_copies <= 0:
		ev = -24.0 * mult if declared_ready else -6.0 * mult
	else:
		var race := 1.0 / (1.0 + 0.12 * turns_left * (0.55 + 0.85 * float(opp_ready_cnt) + 0.25 * max_opp_melds))
		var p_self := clampf((1.0 - exp(-float(self_copies) * turns_left / float(unseen_total))) * race, 0.0, 0.85)
		var p_ron_raw := clampf((1.0 - exp(-float(ron_copies) * 1.8 * turns_left / float(unseen_total))) * race, 0.0, 0.85) if ron_copies > 0 else 0.0
		var p_ron := (1.0 - p_self) * p_ron_raw * 0.65
		ev = p_self * (self_ev_sum / float(self_copies)) + (p_ron * (ron_ev_sum / float(ron_copies)) if ron_copies > 0 else 0.0)

		if declared_ready:
			var p_opp_win := clampf((1.0 - p_self - p_ron) * (0.28 + 0.18 * float(opp_ready_cnt) + 0.08 * max_opp_melds), 0.05, 0.78)
			var kill_ready_cost := p_opp_win * CFG.SCORE_KILL_READY * mult
			var lock_risk := (1.0 - p_self - p_ron) * (0.04 + 0.09 * float(opp_ready_cnt)) * (24.0 * mult) * clampf(turns_left / 8.0, 0.2, 1.2)
			ev -= (kill_ready_cost + lock_risk) * float(ctx.w_ready_scale)

		if wall_rem <= 28:
			ev += (6.0 + 2.0 * float(ctx.own_chicks)) * mult * clampf((28.0 - float(wall_rem)) / 28.0, 0.0, 1.0)

	cache[key] = ev
	return ev


static func _shanten1_ev(hand13: Array, melds: Array, ctx: Dictionary) -> float:
	var seen: Dictionary = ctx.seen
	var counts := Tiles.hand_to_counts_array(hand13)
	var imp_copies := 0
	var imp_ev_sum := 0.0

	for idx in 27:
		if not _tile_could_connect(counts, idx):
			continue
		var t := Tiles.from_index(idx)
		var rem := maxi(0, 4 - int(seen.get(t, 0)))
		if rem <= 0:
			continue
		var h14 := hand13.duplicate()
		h14.append(t)
		if Shanten.shanten(h14, melds) != 0:
			continue

		var best_after_d: Array = []
		var best_proxy := -1e9
		var checked_d := {}
		for d_raw in h14:
			var d := str(d_raw)
			if d == t or checked_d.has(d):
				continue
			checked_d[d] = true
			var after_d := h14.duplicate()
			after_d.erase(d)
			if Shanten.shanten(after_d, melds) == 0:
				var o := _quick_outs(after_d, melds, 0, seen)
				var p_score := float(o) * 4.0 + ValueModel.potential_pattern(after_d, melds)
				if p_score > best_proxy:
					best_proxy = p_score
					best_after_d = after_d
		if not best_after_d.is_empty():
			var seen_plus := seen.duplicate(false)
			seen_plus[t] = int(seen_plus.get(t, 0)) + 1
			var sub_ctx := ctx.duplicate(false)
			sub_ctx["seen"] = seen_plus
			sub_ctx["unseen_total"] = maxi(1, int(ctx.unseen_total) - 1)
			sub_ctx["turns_left"] = maxf(1.0, float(ctx.turns_left) - 1.0)
			sub_ctx["tenpai_cache"] = {}
			var next_ev := _tenpai_ev(best_after_d, melds, false, sub_ctx)
			imp_copies += rem
			imp_ev_sum += float(rem) * next_ev

	var mult := float(ctx.mult)
	if imp_copies <= 0:
		return -8.0 * mult
	var p_imp := 1.0 - exp(-float(imp_copies) * float(ctx.turns_left) / float(ctx.unseen_total))
	return p_imp * 0.72 * (imp_ev_sum / float(imp_copies))


static func _effective_dealin_p(item: Dictionary, meta: Dictionary, fv: PackedFloat32Array, ctx: Dictionary) -> float:
	var wd := float(meta.get("wait_model_danger", float(fv[28]) if fv.size() > 28 else 0.0))
	var safe_r := bool(meta.get("safe_vs_all_ready", (float(fv[24]) > 0.5) if fv.size() > 24 else false))
	var suji_s := float(fv[26]) if fv.size() > 26 else 0.0
	var kabe_s := float(fv[27]) if fv.size() > 27 else 0.0
	var seen_c := int(meta.get("seen_count", 0))
	var disc_o := bool(meta.get("discarded_by_others", false))
	var threat := float(meta.get("threat", 0.0))
	var eff_p := maxf(float(item.get("p_dealin", 0.0)), 0.14 * wd * clampf(threat + 0.25, 0.25, 1.25))
	if bool(ctx.any_opp_ready) and safe_r:
		eff_p *= 0.15
	elif disc_o or seen_c >= 3:
		eff_p *= 0.50
	elif suji_s > 0.5 or kabe_s > 0.5:
		eff_p *= 0.78
	return eff_p


static func _discard_threats(obs: Observation, seat: int, wall: int, tile_vals: Dictionary) -> Array:
	var threats := []
	for p in obs.players:
		if int(p.seat) == seat:
			continue
		var exposed := 0
		var suits := [0, 0, 0]
		for meld in p.melds:
			if bool(meld.concealed):
				continue
			exposed += 1
			var tile := Tiles.value_index(str(meld.tile))
			if tile >= 0:
				suits[tile / 9] += 1
		if not bool(p.ready) and exposed < 3 and (wall > 24 or exposed < 2):
			continue
		var tenpai_p := 1.0 if bool(p.ready) or exposed == 4 else minf(0.85, 0.025 + 0.026 * int(p.discard_count) + 0.11 * exposed)
		var value := 16.0 + (18.0 if bool(p.ready) else 0.0) + 3.0 * exposed
		value += _meld_chick_value(p.melds, tile_vals) + ValueModel.kong_base(p.melds, seat)
		for tile in p.discards:
			if Tiles.is_chicken(tile):
				value += float(tile_vals.get(tile, 0.0))
		var suit := -1
		if exposed >= 2 and int(suits.max()) == exposed:
			suit = suits.find(exposed)
			value += CFG.SCORE_FLUSH * 0.35
		threats.append({"discards": p.discards, "p": tenpai_p, "loss": value, "suit": suit})
	return threats


static func _threat_risk(item: Dictionary, meta: Dictionary, fv: PackedFloat32Array, threats: Array) -> float:
	var tile := str(item.tile)
	var index := Tiles.value_index(tile)
	var seen := int(meta.get("seen_count", 0))
	var rank := index % 9 + 1
	var visibility := [1.0, 1.0, 0.68, 0.25, 0.18]
	var shape := 1.0 if rank in [3, 4, 5, 6, 7] else 0.65
	var kabe := float(fv[27]) if fv.size() > 27 else 0.0
	var cost := 0.0
	for threat in threats:
		var suji := 0
		for d in [-3, 3]:
			if rank + d in range(1, 10) and Tiles.from_index(index + d) in threat.discards:
				suji += 1
		var safety := 0.15 if tile in threat.discards else (1.0 - 0.16 * suji) * (1.0 - 0.30 * kabe)
		var flush := 1.25 if index / 9 == int(threat.suit) else (0.65 if int(threat.suit) >= 0 else 1.0)
		cost += float(threat.p) * float(threat.loss) * 0.10 * shape * visibility[clampi(seen, 0, 4)] * safety * flush
	return cost


static func _discard_risk_cost(item: Dictionary, meta: Dictionary, ctx: Dictionary) -> float:
	var fv: PackedFloat32Array = item.get("features", PackedFloat32Array())
	var eff_p := _effective_dealin_p(item, meta, fv, ctx)
	var loss_size := (
		16.0
		+ 18.0 * (1.0 if bool(ctx.any_opp_ready) else 0.0)
		+ ((20.0 + 4.0 * float(ctx.own_chicks)) if bool(ctx.is_post_kong_turn) else 0.0)
	) * float(ctx.mult)
	var threats: Array = ctx.discard_threats
	if not threats.is_empty() and float(item.get("p_dealin", 0.0)) >= 0.20:
		var modeled := _threat_risk(item, meta, fv, threats) * float(ctx.mult)
		return maxf(eff_p * loss_size, modeled)
	return eff_p * loss_size


static func _tile_could_connect(counts: PackedInt32Array, idx: int) -> bool:
	if counts[idx] > 0:
		return true
	var rank := idx % 9
	var suit_base := (idx / 9) * 9
	for d in [-2, -1, 1, 2]:
		var r: int = rank + int(d)
		if r >= 0 and r < 9 and counts[suit_base + r] > 0:
			return true
	return false


static func _quick_outs(hand: Array, melds: Array, dist: int, seen: Dictionary) -> int:
	var counts := Tiles.hand_to_counts_array(hand)
	var outs := 0
	for idx in 27:
		if not _tile_could_connect(counts, idx):
			continue
		var t := Tiles.from_index(idx)
		var left := maxi(0, 4 - int(seen.get(t, 0)))
		if left <= 0:
			continue
		var trial := hand.duplicate()
		trial.append(t)
		if dist == 0:
			if RuleEngine.analyze(trial, melds, t).win:
				outs += left
		elif Shanten.shanten(trial, melds) < dist:
			outs += left
	return outs


static func _has_kong(melds: Array) -> bool:
	for m in melds:
		if str(m.get("kind", "")) in ["kong", "add_kong"] and not bool(m.get("robbed", false)):
			return true
	return false


static func _build_seen(obs: Observation) -> Dictionary:
	var seen := {}
	for p in obs.players:
		for t in p.discards:
			var ts := str(t)
			seen[ts] = int(seen.get(ts, 0)) + 1
		for m in p.melds:
			var mt := str(m.get("tile", "hidden0"))
			if mt != "" and mt != "hidden0":
				var cnt := 3 if str(m.get("kind", "")) == "pung" else 4
				seen[mt] = int(seen.get(mt, 0)) + cnt
	var seat := obs.viewer_seat
	if seat >= 0 and seat < obs.players.size():
		for t in obs.players[seat].concealed:
			var ts := str(t)
			seen[ts] = int(seen.get(ts, 0)) + 1
	return seen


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
