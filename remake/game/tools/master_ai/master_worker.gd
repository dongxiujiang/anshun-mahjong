extends SceneTree
## 持久批量无头对局工作进程：严格使用正式规则 Round / ScoringEngine，按批次执行并输出 base64 Float32 轨迹。

const Round := preload("res://src/domain/Round.gd")
const Catalog := preload("res://src/domain/TileCatalog.gd")
const Scoring := preload("res://src/anshun/scoring/ScoringEngine.gd")
const Tiles := preload("res://src/anshun/scoring/Tiles.gd")
const Shanten := preload("res://src/anshun/scoring/Shanten.gd")
const Kong := preload("res://src/anshun/scoring/KongRules.gd")
const Ai := preload("res://src/ai/AiPlayer.gd")
const Observation := preload("res://src/ai/AiObservation.gd")
const MasterFeatures := preload("res://src/ai/MasterFeatures.gd")
const ProFeatures := preload("res://src/ai/ProFeatures.gd")
const MasterPolicy := preload("res://src/ai/MasterPolicy.gd")
const ProSearch := preload("res://src/ai/ProSearch.gd")

var _policy_cache := {} # key: path -> {"mtime": int, "pol": MasterPolicy}


func _get_policy(path: String) -> MasterPolicy:
	if path == "" or not FileAccess.file_exists(path):
		return null
	var mtime := int(FileAccess.get_modified_time(path))
	if _policy_cache.has(path):
		var cached: Dictionary = _policy_cache[path]
		if int(cached.mtime) == mtime:
			return cached.pol
	var pol := MasterPolicy.new()
	if not pol.load_binary(path):
		return null
	if _policy_cache.size() >= 16:
		_policy_cache.clear()
	_policy_cache[path] = {"mtime": mtime, "pol": pol}
	return pol


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		printerr("ERROR: missing job box path")
		quit(1)
		return
	var box: String = args[0]
	var idle := Time.get_ticks_msec()
	while Time.get_ticks_msec() - idle < 600000 and DirAccess.dir_exists_absolute(box.get_base_dir()):
		if not FileAccess.file_exists(box):
			OS.delay_msec(3)
			continue
		var file := FileAccess.open(box, FileAccess.READ)
		if file == null:
			OS.delay_msec(5)
			continue
		var content := file.get_as_text()
		file.close()
		if content.is_empty():
			OS.delay_msec(5)
			continue
		var parsed := JSON.new()
		if parsed.parse(content) != OK or not (parsed.data is Dictionary):
			printerr("ERROR: malformed job json")
			quit(1)
			return
		DirAccess.remove_absolute(box)
		idle = Time.get_ticks_msec()
		var job: Dictionary = parsed.data
		if job.get("quit", false):
			break
		var batch_out := _run_batch(job)
		if batch_out.is_empty():
			printerr("ERROR: batch failed")
			quit(1)
			return
		print("BATCH " + JSON.stringify(batch_out))
	quit(0)


func _run_batch(job: Dictionary) -> Dictionary:
	var models: Dictionary = job.get("models", {})
	var loaded_models := {}
	for role_key in models:
		var pol := _get_policy(str(models[role_key]))
		if pol == null:
			printerr("ERROR: failed loading model " + str(models[role_key]))
			return {}
		loaded_models[role_key] = pol

	var deals: Array = job.get("deals", [])
	var collect := bool(job.get("collect_samples", false))
	var record_roles: Array = job.get("record_roles", [])
	var explore := bool(job.get("explore", false))
	var explore_roles: Array = job.get("explore_roles", ["master", "pro"])
	var temperature := float(job.get("temperature", 1.0))
	var feature_version := int(job.get("feature_version", 1))
	var search_roles: Array = job.get("pro_search_roles", [])
	var search_cfg: Dictionary = job.get("pro_search_cfg", {})
	for role in search_roles:
		if not loaded_models.has(role) or loaded_models[role].model_version not in [2, 3] or (explore and explore_roles.has(role)):
			printerr("ERROR: ProSearch roles require a v2 or v3 model and deterministic decisions")
			return {}

	var games_out := []
	for d in deals:
		var res := _play_one(d, loaded_models, collect, record_roles, explore, explore_roles, temperature, feature_version, search_roles, search_cfg)
		if res.is_empty():
			return {}
		games_out.append(res)
	return {"games": games_out}


func _play_one(deal_spec: Dictionary, loaded_models: Dictionary, collect: bool, record_roles: Array, explore: bool, explore_roles: Array, temperature: float, feature_version: int, search_roles: Array, search_cfg: Dictionary) -> Dictionary:
	var wall_seed := int(deal_spec.get("wall_seed", 1))
	var dealer := int(deal_spec.get("dealer", 0))
	var roles: Array = deal_spec.get("roles", ["medium", "medium", "medium", "medium"])
	var rng_seed := int(deal_spec.get("rng_seed", wall_seed ^ 0x9e3779b9))

	var dice := RandomNumberGenerator.new()
	dice.seed = wall_seed ^ 0x53a41
	var game := Round.new()
	if not game.start(dealer, dice.randi_range(1, 6), dice.randi_range(1, 6), Catalog.values(wall_seed)):
		return {}
	if not game.begin_dealer_turn():
		return {}

	var rngs := []
	var ready_turns := [-1, -1, -1, -1]
	var discard_counts := [0, 0, 0, 0]
	var samples_by_seat := [[], [], [], []]

	for s in 4:
		var r := RandomNumberGenerator.new()
		r.seed = rng_seed ^ (s * 7907 + 131)
		rngs.append(r)
		var hand_vals: Array = game.players[s].hand.map(func(id): return game.wall.value(id))
		if Round.Rules.is_tenpai(hand_vals, []):
			ready_turns[s] = 0

	var last_discard_sample_idx := [-1, -1, -1, -1]

	for _step in 420:
		if game.phase == "settled":
			var ledger := Scoring.settle(game.settlement_facts())
			var deal_in_seat := -1
			if not ledger.winners.is_empty() and not game.round_meta.self_draw and not game.round_meta.robbed_kong:
				deal_in_seat = int(game.round_meta.discard_seat)
			var dealt_in_flags := [0, 0, 0, 0]
			if deal_in_seat in range(4):
				dealt_in_flags[deal_in_seat] = 1
				var lidx: int = last_discard_sample_idx[deal_in_seat]
				if lidx >= 0 and lidx < samples_by_seat[deal_in_seat].size():
					samples_by_seat[deal_in_seat][lidx]["direct_dealin"] = 1
			var win_flags := [0, 0, 0, 0]
			for w in ledger.winners:
				var wi := int(w)
				if wi in range(4):
					win_flags[wi] = 1

			var out := {
				"wall_seed": wall_seed,
				"dealer": dealer,
				"roles": roles,
				"deltas": ledger.deltas,
				"ready_turns": ready_turns,
				"wins": win_flags,
				"dealt_in": dealt_in_flags,
			}
			if deal_spec.has("pair_id"):
				out["pair_id"] = deal_spec["pair_id"]
			if deal_spec.has("pair_arm"):
				out["pair_arm"] = deal_spec["pair_arm"]
			if deal_spec.has("rng_seed"):
				out["rng_seed"] = rng_seed
			if collect:
				out["samples"] = samples_by_seat
			return out

		if game.phase == "ready_draw":
			if not game.finish_draw_animation(game.turn, game.prompt_id):
				return {}
			continue

		var moved := false
		for seat in 4:
			var legal := game.choices(seat)
			if legal.is_empty():
				continue
			var view := game.snapshot_for(seat)
			var role := str(roles[seat])
			var need_record := collect and (record_roles.is_empty() or record_roles.has(role))
			var pick := _choose(role, view, game, loaded_models, rngs[seat], explore, explore_roles, temperature, search_roles, search_cfg)
			if pick.is_empty():
				return {}
			var is_discard := str(pick.action) in ["discard", "ready"]
			if is_discard:
				last_discard_sample_idx[seat] = -1

			if need_record:
				var eval_res: Dictionary = pick.get("eval", {})
				var pol_ver := 0
				if loaded_models.has(role):
					pol_ver = int(loaded_models[role].model_version)
				var state_vec: PackedFloat32Array
				var cand_list: Array
				if not eval_res.is_empty() and eval_res.has("candidates") and (pol_ver == 0 or pol_ver == feature_version):
					state_vec = eval_res.state
					cand_list = eval_res.candidates
				else:
					var ext: Dictionary = ProFeatures.extract(view, feature_version) if feature_version in [2, 3] else MasterFeatures.extract(view)
					state_vec = ext.state
					cand_list = ext.candidates

				var act_dim := ProFeatures.action_dim(feature_version) if feature_version in [2, 3] else MasterFeatures.ACTION_DIM
				if (cand_list.size() >= 2 or (feature_version in [2, 3] and is_discard)) and str(pick.action) not in ["win", "self_win"]:
					var picked_val := ""
					var pid := int(pick.get("tile_id", -1))
					if pid >= 0:
						for f in view.players[seat].hand:
							if int(f.id) == pid:
								picked_val = str(f.value)
								break
					if picked_val == "" and str(view.get("phase", "")) == "response":
						picked_val = str(view.choices.get("value", ""))

					var chosen_idx := -1
					for ci in cand_list.size():
						var c: Dictionary = cand_list[ci]
						if str(c.action) == str(pick.action):
							if str(c.action) == "pass" or int(c.tile_id) == pid or (picked_val != "" and str(c.tile) == picked_val):
								chosen_idx = ci
								break
					if chosen_idx >= 0:
						var flat := PackedFloat32Array()
						flat.resize(cand_list.size() * act_dim)
						for ci in cand_list.size():
							var fv: PackedFloat32Array = cand_list[ci].features
							var base := ci * act_dim
							for fi in act_dim:
								flat[base + fi] = fv[fi]
						var old_logp := 0.0
						var v_pred := 0.0
						if not eval_res.is_empty():
							v_pred = float(eval_res.get("v_points", 0.0)) / MasterPolicy.NET_SCALE_POINTS
							var ranked_items: Array = eval_res.get("ranked", [])
							if explore and explore_roles.has(role) and absf(temperature - 1.0) > 1e-4 and not ranked_items.is_empty():
								var eff_temp := maxf(0.05, temperature)
								var max_l := float(ranked_items[0].logit)
								var total_w := 0.0
								var chosen_w := 0.0
								for item in ranked_items:
									var w := exp(clampf((float(item.logit) - max_l) / eff_temp, -40.0, 0.0))
									total_w += w
									if int(item.candidate_index) == chosen_idx:
										chosen_w = w
								if total_w > 0.0:
									old_logp = log(maxf(1e-30, chosen_w / total_w))
							else:
								for item in ranked_items:
									if int(item.candidate_index) == chosen_idx:
										old_logp = log(maxf(1e-30, float(item.prob)))
										break
						samples_by_seat[seat].append({
							"s": Marshalls.raw_to_base64(state_vec.to_byte_array()),
							"c": Marshalls.raw_to_base64(flat.to_byte_array()),
							"k": cand_list.size(),
							"a": chosen_idx,
							"lp": old_logp,
							"v": v_pred,
							"t": discard_counts[seat],
							"direct_dealin": 0,
						})
						if is_discard:
							last_discard_sample_idx[seat] = samples_by_seat[seat].size() - 1

			if is_discard:
				discard_counts[seat] += 1
				if ready_turns[seat] < 0:
					var h_after: Array = []
					for f in view.players[seat].hand:
						if int(f.id) != int(pick.tile_id):
							h_after.append(f.value)
					if Round.Rules.is_tenpai(h_after, view.players[seat].melds):
						ready_turns[seat] = discard_counts[seat]

			if not game.submit(seat, int(legal.prompt_id), str(pick.action), int(pick.tile_id)):
				return {}
			moved = true
			break
		if not moved:
			break
	return {}


func _choose(role: String, view: Dictionary, game: Round, loaded_models: Dictionary, rng: RandomNumberGenerator, explore: bool, explore_roles: Array, temperature: float, search_roles: Array, search_cfg: Dictionary) -> Dictionary:
	if loaded_models.has(role):
		var pol: MasterPolicy = loaded_models[role]
		if search_roles.has(role):
			return ProSearch.decide(view, pol, false, 1.0, null, search_cfg)
		return pol.decide(view, explore and explore_roles.has(role), temperature, rng)
	match role:
		"low", "medium", "high", "speed", "defense", "aggressive":
			return Ai.decide(view, role)
		"oracle":
			return _oracle_decide(view, game)
		"random":
			return _random_decide(view, rng)
	return {}


func _style_decide(view: Dictionary, style: String) -> Dictionary:
	var legal: Dictionary = view.get("choices", {})
	var actions: Array = legal.get("actions", [])
	if "self_win" in actions:
		return {"action": "self_win", "tile_id": -1, "prompt_id": legal.prompt_id}
	if "win" in actions:
		return {"action": "win", "tile_id": legal.tile_id, "prompt_id": legal.prompt_id}
	if actions == ["pass"]:
		return {"action": "pass", "tile_id": legal.get("tile_id", -1), "prompt_id": legal.prompt_id}
	var obs := Observation.new(view)
	var pol := Ai.new("medium")
	match style:
		"speed":
			pol.tenpai_weight = 105.0
			pol.distance_weight = -125.0
			pol.outs_weight = 4.0
			pol.defense_weight = 0.08
			pol.risk_inflation = 0.05
			pol.safety_margin = 1.0
			pol.ready_bonus = 6.0
		"defense":
			pol.defense_weight = 1.5
			pol.risk_inflation = 1.8
			pol.safety_margin = 12.0
			pol.ready_bonus = 0.0
		"aggressive":
			pol.tenpai_weight = 3.0
			pol.distance_weight = -10.0
			pol.outs_weight = 0.25
			pol.defense_weight = 0.05
			pol.risk_inflation = 0.0
			pol.safety_margin = 0.0
	var picked: Dictionary = {"action": pol._decide_response(obs), "tile_id": legal.tile_id} if view.phase == "response" else pol._decide_turn(obs)
	if not picked.is_empty():
		picked["prompt_id"] = legal.prompt_id
	return picked


func _random_decide(view: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var legal: Dictionary = view.get("choices", {})
	var actions: Array = legal.get("actions", [])
	if "self_win" in actions:
		return {"action": "self_win", "tile_id": -1, "prompt_id": legal.prompt_id}
	if "win" in actions:
		return {"action": "win", "tile_id": legal.tile_id, "prompt_id": legal.prompt_id}
	var opts := []
	for a in actions:
		if a in ["discard", "ready", "add_kong", "concealed_kong"]:
			for tid in legal.get(a + "_ids", []):
				opts.append({"action": a, "tile_id": int(tid), "prompt_id": legal.prompt_id})
		else:
			opts.append({"action": a, "tile_id": int(legal.get("tile_id", -1)), "prompt_id": legal.prompt_id})
	return opts[rng.randi_range(0, opts.size() - 1)]


func _oracle_decide(view: Dictionary, game: Round) -> Dictionary:
	var hands := []
	var melds := []
	for p in game.players:
		hands.append(p.hand.map(func(id): return game.wall.value(id)))
		melds.append(p.melds)
	var upcoming := []
	var head: int = game.wall.peek_head()
	for offset in game.wall.COUNT:
		var id := posmod(head + offset, game.wall.COUNT)
		if not game.wall.is_taken(id):
			upcoming.append(game.wall.value(id))
	var seat := int(view.viewer_seat)
	var legal: Dictionary = view.choices
	var actions: Array = legal.actions
	var offered: int = legal.get("tile_id", -1)
	for win in ["self_win", "win"]:
		if win in actions:
			return {"action": win, "tile_id": offered, "prompt_id": legal.prompt_id}
	if view.phase == "response":
		for action in ["kong", "pong"]:
			if action not in actions:
				continue
			var after: Array = hands[seat].duplicate()
			for _i in (3 if action == "kong" else 2):
				after.erase(legal.value)
			var distance := Shanten.shanten(after, melds[seat] + [{"kind": "pung" if action == "pong" else "kong", "tile": legal.value}])
			if distance <= Shanten.shanten(hands[seat], melds[seat]):
				return {"action": action, "tile_id": offered, "prompt_id": legal.prompt_id}
		return {"action": "pass", "tile_id": offered, "prompt_id": legal.prompt_id}
	for action in ["concealed_kong", "add_kong"]:
		if action in actions:
			return {"action": action, "tile_id": legal[action + "_ids"][0], "prompt_id": legal.prompt_id}
	if "discard" not in actions:
		return {"action": "pass", "tile_id": offered, "prompt_id": legal.prompt_id}
	var live := {}
	for h in hands:
		for tile in h:
			live[tile] = int(live.get(tile, 0)) + 1
	for group in melds:
		for meld in group:
			live[meld.tile] = int(live.get(meld.tile, 0)) + (3 if meld.kind == "pung" else 4)
	for player in view.players:
		for face in player.discards:
			live[face.value] = int(live.get(face.value, 0)) + 1
	var candidates := {}
	var best := {}
	var best_score := -INF
	var waiting := []
	for other in 4:
		if other != seat and Shanten.shanten(hands[other], melds[other]) == 0:
			waiting.append(other)
	for face in view.players[seat].hand:
		if face.id not in legal.discard_ids or candidates.has(face.value):
			continue
		candidates[face.value] = true
		var after: Array = hands[seat].duplicate()
		after.erase(face.value)
		var distance := Shanten.shanten(after, melds[seat])
		var score := -100.0 * distance
		for tile in Tiles.all_values():
			var available := 4 - int(live.get(tile, 0))
			if available > 0 and Shanten.shanten(after + [tile], melds[seat]) < distance:
				score += available
		for other in waiting:
			if not Round.Rules.can_win_on(hands[other], melds[other], face.value):
				continue
			var pattern := Round.Rules.analyze(hands[other] + [face.value], melds[other], face.value)
			if view.players[other].ready or face.id in legal.ready_ids or view.draw_kind != "none" or Kong.has_self_kong(melds[other]) or pattern.all_triplets or pattern.seven_pairs or pattern.flush or Round.Rules.special_pattern_key(pattern) != "":
				score -= 400.0
		for draw_index in range(3, upcoming.size(), 4):
			if Shanten.shanten(after + [upcoming[draw_index]], melds[seat]) < distance:
				score += 30.0 / (1.0 + draw_index / 4.0)
		if score > best_score:
			best_score = score
			best = {"action": "ready" if face.id in legal.ready_ids else "discard", "tile_id": face.id, "prompt_id": legal.prompt_id}
	return best
