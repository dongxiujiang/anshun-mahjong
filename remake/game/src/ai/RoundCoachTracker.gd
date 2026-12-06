extends RefCounted
## 记录本家每一手的公开操作快照，并在结算时提炼 1–3 个最关键失误手供大师复盘。

const Ai := preload("res://src/ai/AiPlayer.gd")
const MasterPolicy := preload("res://src/ai/MasterPolicy.gd")
const Teaching := preload("res://src/ai/AiTeaching.gd")
const Catalog := preload("res://src/domain/TileCatalog.gd")

var _round_key := ""
var _entries: Array = []


func clear() -> void:
	_round_key = ""
	_entries.clear()


func ensure_round(room_key: String) -> void:
	if _round_key != room_key:
		_round_key = room_key
		_entries.clear()


func record_submission(full_view: Dictionary, action: String, tile_id: int) -> bool:
	var job := Teaching.job_for(full_view, "high")
	if job.is_empty():
		return false
	var view: Dictionary = job.view
	var actions: Array = view.choices.get("actions", [])
	if actions.size() <= 1 and action in ["pass", "win", "self_win"]:
		return false
	if action in ["win", "self_win"]:
		return false
	var key := "%s/%d" % [str(job.room_instance_id), int(job.round_number)]
	ensure_round(key)
	var prompt_id := int(job.prompt_id)
	if not _entries.is_empty() and int(_entries.back().prompt_id) == prompt_id:
		return false

	var seat := int(job.seat)
	var player: Dictionary = view.players[seat]
	var chosen_tile := ""
	if str(view.phase) == "response":
		chosen_tile = str(view.choices.get("value", ""))
	elif tile_id >= 0:
		for f in player.hand:
			if int(f.id) == tile_id:
				chosen_tile = str(f.value)
				break

	var hand_labels := PackedStringArray()
	var hand_vals := []
	for f in player.hand:
		hand_vals.append(str(f.value))
	hand_vals = Teaching.Tiles.sort_hand(hand_vals)
	for v in hand_vals:
		hand_labels.append(Teaching.tile_name(str(v)))

	_entries.append({
		"turn": int(player.discard_count) + 1,
		"phase": str(view.phase),
		"prompt_id": prompt_id,
		"view": view,
		"hand_summary": " ".join(hand_labels),
		"hand_tiles": hand_vals.duplicate(),
		"chosen_action": action,
		"chosen_tile_id": tile_id,
		"chosen_tile": chosen_tile,
	})
	return true


func analyze_round(policy_override: MasterPolicy = null, max_mistakes: int = 3, min_delta_q: float = 1.5) -> Array:
	var pol: MasterPolicy = policy_override if policy_override != null else Ai.pro_policy()
	if pol == null or not pol.loaded:
		pol = Ai.master_policy() if policy_override == null else policy_override
	if pol == null or not pol.loaded or _entries.is_empty():
		return []

	var mistakes := []
	for entry in _entries:
		var view: Dictionary = entry.view
		var eval := pol.evaluate(view)
		var ranked: Array = eval.get("ranked", [])
		if ranked.size() < 2:
			continue
		var best: Dictionary = ranked[0]
		var chosen := Teaching.find_candidate(
			ranked,
			str(entry.chosen_action),
			int(entry.chosen_tile_id),
			str(entry.chosen_tile)
		)
		if chosen.is_empty():
			continue
		if str(chosen.action) == str(best.action) and str(chosen.tile) == str(best.tile):
			continue
		var delta_q := float(best.q_points) - float(chosen.q_points)
		if delta_q < min_delta_q:
			continue
		var reasons := Teaching.build_reasons(best, chosen)
		var chosen_detail := Teaching.analyze_option(view, str(chosen.action), str(chosen.tile), float(chosen.p_dealin), chosen.get("meta", {}))
		var best_detail := Teaching.analyze_option(view, str(best.action), str(best.tile), float(best.p_dealin), best.get("meta", {}))
		var opponent_notes := Teaching.analyze_opponents(view)
		mistakes.append({
			"turn": int(entry.turn),
			"phase": str(entry.phase),
			"prompt_id": int(entry.prompt_id),
			"hand_summary": str(entry.hand_summary),
			"hand_tiles": entry.get("hand_tiles", []).duplicate(),
			"chosen_action": str(entry.chosen_action),
			"chosen_tile": str(entry.chosen_tile),
			"chosen_label": Teaching.format_choice_label(str(chosen.action), str(chosen.tile)),
			"chosen_q": float(chosen.q_points),
			"chosen_dealin": float(chosen.p_dealin),
			"chosen_detail": chosen_detail,
			"best_action": str(best.action),
			"best_tile": str(best.tile),
			"best_label": Teaching.format_choice_label(str(best.action), str(best.tile)),
			"best_q": float(best.q_points),
			"best_dealin": float(best.p_dealin),
			"best_detail": best_detail,
			"opponent_notes": opponent_notes,
			"delta_q": delta_q,
			"reasons": reasons,
		})

	mistakes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if not is_equal_approx(float(a.delta_q), float(b.delta_q)):
			return float(a.delta_q) > float(b.delta_q)
		return int(a.turn) < int(b.turn)
	)
	if mistakes.size() > max_mistakes:
		return mistakes.slice(0, max_mistakes)
	return mistakes
