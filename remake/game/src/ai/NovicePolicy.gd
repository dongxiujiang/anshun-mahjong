extends "res://src/ai/AiStylePolicy.gd"
const Config := preload("res://src/ai/NoviceConfig.gd")
var rng := RandomNumberGenerator.new()
var recent_seen := {}
var attentive := false
var collecting := false
var mistake := false
var ranked_options := []
var mistake_probability := Config.MISTAKE_PROBABILITY
var remembered_safety_margin := 0.0

class RememberedRisk extends OPPONENT:
	var danger := {}
	func risk(_context: Dictionary, tile: String, source_ready: bool = false, after_self_kong: bool = false, rob_kong: bool = false, source: int = -1, own_chickens: float = 0.0, own_called: bool = false) -> Dictionary:
		if danger.is_empty(): return {"probability":0.0, "loss":0.0}
		return super.risk(danger, tile, source_ready, after_self_kong, rob_kong, source, own_chickens, own_called)

func _init() -> void:
	super("low")

func choose(view: Dictionary) -> Dictionary:
	var legal: Dictionary = view.get("choices", {})
	if legal.is_empty(): return {}
	if "self_win" in legal.actions:
		return {"action": "self_win", "tile_id": -1, "prompt_id": legal.prompt_id}
	if "win" in legal.actions:
		return {"action": "win", "tile_id": legal.tile_id, "prompt_id": legal.prompt_id}
	if legal.actions == ["pass"]:
		return {"action": "pass", "tile_id": legal.get("tile_id", -1), "prompt_id": legal.prompt_id}
	var obs := Observation.new(view)
	var seat := obs.viewer_seat
	rng.seed = str([seat, legal.prompt_id, obs.players[seat].concealed, obs.wall_remaining]).hash()
	var risk_model := RememberedRisk.new()
	for player in obs.players:
		if player.seat != seat and (player.ready or player.melds.size() >= Config.THREAT_MELDS):
			attentive = true
	if attentive:
		var memory := Observation.new(view)
		for player in memory.players:
			var start := maxi(0, player.discards.size() - Config.REMEMBER_DISCARDS_PER_SEAT)
			player.discards = player.discards.slice(start)
			player.discard_ids = player.discard_ids.slice(start)
		for tile in memory.charge_chickens.keys():
			var info: Dictionary = memory.charge_chickens[tile]
			if info.get("location","") == "discard" and not info.get("discard_id",-1) in memory.players[info.owner].discard_ids:
				memory.charge_chickens.erase(tile)
		recent_seen = _seen_map(memory, seat)
		risk_model.danger = OPPONENT.new().observe(memory, seat, recent_seen)
	else:
		defense_weight = 0.0
		retreat_threat = 2.0
	opponent_model = risk_model
	mcts._opponent_model = risk_model
	# The original final safety tie-break uses all discards. Apply it below using recent tiles.
	remembered_safety_margin = safety_margin
	safety_margin = 0.0
	var pick: Dictionary
	if view.phase == "response":
		pick = {"action":_decide_response(obs), "tile_id":legal.tile_id}
	else:
		pick = _decide_turn(obs)
	if not pick.is_empty(): pick["prompt_id"] = legal.prompt_id
	return pick

func _pick_discard(obs: Observation, seat: int) -> Dictionary:
	collecting = true
	mistake = rng.randf() < mistake_probability
	var best := super._pick_discard(obs, seat)
	collecting = false
	if best.is_empty(): return best
	if attentive and risk_strength >= safety_threat and obs.wall_remaining <= safety_wall_limit:
		var safe := best
		for option in ranked_options:
			if option.merit < best.merit - remembered_safety_margin: continue
			if int(recent_seen.get(option.tile, 0)) > int(recent_seen.get(safe.tile, 0)): safe = option
		best = safe
	if not mistake or best.declare_ready: return best
	var sorted := ranked_options.duplicate()
	sorted.sort_custom(func(a,b): return a.merit > b.merit)
	var distinct := []
	var tiles := []
	for option in sorted:
		if option.tile in tiles: continue
		tiles.append(option.tile)
		distinct.append(option)
		if distinct.size() >= Config.TOP_DISCARDS: break
	var alternatives := distinct.filter(func(o): return o.tile != best.tile)
	if alternatives.is_empty(): return best
	return alternatives[rng.randi_range(0, alternatives.size()-1)]

func _discard_options(obs: Observation, seat: int, hand: Array, melds: Array, seen: Dictionary, context: Dictionary, values: Array, ready: Array = [], after_kong: bool = false) -> Array:
	var options := super._discard_options(obs, seat, hand, melds, seen, context, values, ready, after_kong)
	if not collecting or options.is_empty(): return options
	var included := {}
	var waiting := []
	var lowest := 99
	for option in options:
		included[option.tile] = true
		lowest = mini(lowest, option.distance)
		if option.distance == 0:
			var kept := hand.duplicate()
			kept.erase(option.tile)
			if RuleEngine.is_tenpai(kept, melds): waiting.append(option)
	if not waiting.is_empty():
		options = waiting
	elif mistake and lowest > 0:
		for tile in values:
			if included.has(tile): continue
			var kept := hand.duplicate()
			kept.erase(tile)
			if Shanten.shanten(kept, melds) <= lowest + Config.MAX_EXTRA_SHANTEN_ON_MISTAKE:
				options.append(_evaluate_hand(obs, seat, kept, melds, seen, context, tile, false, after_kong))
	ranked_options = options
	return options

# Keep a genuine legal wait when claiming a tile or converting an existing pong to a kong.
func _claim_preserves_wait(obs: Observation, seat: int, tile: String, kind: String) -> bool:
	var p: Dictionary = obs.players[seat]
	var hand: Array = p.concealed.duplicate()
	var melds: Array = p.melds.duplicate(true)
	var called := RuleEngine.is_tenpai(hand, melds) if hand.size() % 3 == 1 else false
	if hand.size() % 3 == 2:
		for discard in obs.values_for("discard"):
			var kept := hand.duplicate()
			kept.erase(discard)
			if RuleEngine.is_tenpai(kept, melds):
				called = true
				break
	if not called: return true
	var amount: int = {"pong":2, "kong":3, "concealed_kong":4, "add_kong":1}[kind]
	for _i in amount: hand.erase(tile)
	if kind == "add_kong":
		for meld in melds:
			if meld.kind == "pung" and meld.tile == tile: meld.kind = "add_kong"
	else:
		melds.append({"kind":"pung" if kind == "pong" else "kong","tile":tile,"concealed":kind == "concealed_kong"})
	if kind == "pong":
		for discard in Tiles.to_counts(hand):
			if discard == tile: continue
			var kept := hand.duplicate()
			kept.erase(discard)
			if RuleEngine.is_tenpai(kept, melds): return true
		return false
	return RuleEngine.is_tenpai(hand, melds)

func _pong_helps(obs: Observation, seat: int, tile: String) -> bool:
	return _claim_preserves_wait(obs, seat, tile, "pong") and super._pong_helps(obs, seat, tile)

func _kong_helps(obs: Observation, seat: int, tile: String, exposed: bool, source: int = -1) -> bool:
	return _claim_preserves_wait(obs, seat, tile, "kong" if exposed else "concealed_kong") and super._kong_helps(obs, seat, tile, exposed, source)

func _add_kong_helps(obs: Observation, seat: int, tile: String) -> bool:
	return _claim_preserves_wait(obs, seat, tile, "add_kong") and super._add_kong_helps(obs, seat, tile)
