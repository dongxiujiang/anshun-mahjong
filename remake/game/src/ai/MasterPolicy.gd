extends RefCounted
## 轻量纯 GDScript 神经网络推理器（兼容 DXMA v1 大师与 v2 职业级双架构权重）。

const Features := preload("res://src/ai/MasterFeatures.gd")
const ProFeatures := preload("res://src/ai/ProFeatures.gd")

const MAGIC := "DXMA"
const HEADER_BYTES := 28
const NET_SCALE_POINTS := 20.0

var model_version := 0
var state_dim := 0
var action_dim := 0
var hidden_dim := 0
var proj_dim := 0
var head_dim := 0

var w_in := PackedFloat32Array()
var b_in := PackedFloat32Array()
var w_res := PackedFloat32Array()
var b_res := PackedFloat32Array()
var w_res2 := PackedFloat32Array()
var b_res2 := PackedFloat32Array()
var w_v := PackedFloat32Array()
var b_v := PackedFloat32Array()
var w_g := PackedFloat32Array()
var w_a := PackedFloat32Array()
var b_u := PackedFloat32Array()
var w_2 := PackedFloat32Array()
var b_2 := PackedFloat32Array()
var w_out := PackedFloat32Array()
var b_out := PackedFloat32Array()
var loaded := false


func load_binary(path: String) -> bool:
	loaded = false
	model_version = 0
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return false
	var raw := file.get_buffer(file.get_length())
	file.close()
	if raw.size() < HEADER_BYTES:
		return false
	if raw.slice(0, 4).get_string_from_ascii() != MAGIC:
		return false
	var version := int(raw.decode_u32(4))
	if version not in [1, 2, 3]:
		return false
	var g := int(raw.decode_u32(8))
	var a := int(raw.decode_u32(12))
	var h := int(raw.decode_u32(16))
	var u := int(raw.decode_u32(20))
	var d := int(raw.decode_u32(24))
	var want_g := Features.STATE_DIM if version == 1 else ProFeatures.STATE_DIM
	var want_a := Features.ACTION_DIM if version == 1 else ProFeatures.action_dim(version)
	if g != want_g or a != want_a or h <= 0 or u <= 0 or d <= 0:
		return false
	if version == 3 and (h != 192 or u != 96 or d != 48):
		return false
	var extra_res := (h * h + h) if version in [2, 3] else 0
	var expected_floats := h * g + h + h * h + h + extra_res + h + 1 + u * h + u * a + u + d * u + d + 4 * d + 4
	if raw.size() != HEADER_BYTES + expected_floats * 4:
		return false

	model_version = version
	state_dim = g
	action_dim = a
	hidden_dim = h
	proj_dim = u
	head_dim = d

	var floats := raw.slice(HEADER_BYTES).to_float32_array()
	var off := 0
	w_in = floats.slice(off, off + h * g); off += h * g
	b_in = floats.slice(off, off + h); off += h
	w_res = floats.slice(off, off + h * h); off += h * h
	b_res = floats.slice(off, off + h); off += h
	if version in [2, 3]:
		w_res2 = floats.slice(off, off + h * h); off += h * h
		b_res2 = floats.slice(off, off + h); off += h
	else:
		w_res2 = PackedFloat32Array()
		b_res2 = PackedFloat32Array()
	w_v = floats.slice(off, off + h); off += h
	b_v = floats.slice(off, off + 1); off += 1
	w_g = floats.slice(off, off + u * h); off += u * h
	w_a = floats.slice(off, off + u * a); off += u * a
	b_u = floats.slice(off, off + u); off += u
	w_2 = floats.slice(off, off + d * u); off += d * u
	b_2 = floats.slice(off, off + d); off += d
	w_out = floats.slice(off, off + 4 * d); off += 4 * d
	b_out = floats.slice(off, off + 4)
	loaded = true
	return true


func evaluate(view: Dictionary) -> Dictionary:
	if not loaded:
		return {}
	var ext: Dictionary = ProFeatures.extract(view, model_version) if model_version in [2, 3] else Features.extract(view)
	var state: PackedFloat32Array = ext.state
	var candidates: Array = ext.candidates
	if state.size() != state_dim or candidates.is_empty():
		return {}

	var h := hidden_dim
	var u := proj_dim
	var d := head_dim
	var g := state_dim
	var a_dim := action_dim

	# h0 = silu(W_in @ state + b_in)
	var h0 := PackedFloat32Array()
	h0.resize(h)
	for row in h:
		var acc := b_in[row]
		var base := row * g
		for col in g:
			acc += w_in[base + col] * state[col]
		h0[row] = _silu(acc)

	# h_state = h0 + silu(W_res @ h0 + b_res)
	var h_state := PackedFloat32Array()
	h_state.resize(h)
	for row in h:
		var acc := b_res[row]
		var base := row * h
		for col in h:
			acc += w_res[base + col] * h0[col]
		h_state[row] = h0[row] + _silu(acc)

	if model_version in [2, 3]:
		var h_next := PackedFloat32Array()
		h_next.resize(h)
		for row in h:
			var acc := b_res2[row]
			var base := row * h
			for col in h:
				acc += w_res2[base + col] * h_state[col]
			h_next[row] = h_state[row] + _silu(acc)
		h_state = h_next

	# v_state = W_v @ h_state + b_v
	var v_norm := b_v[0]
	for col in h:
		v_norm += w_v[col] * h_state[col]

	# g_proj = W_g @ h_state + b_u
	var g_proj := PackedFloat32Array()
	g_proj.resize(u)
	for row in u:
		var acc := b_u[row]
		var base := row * h
		for col in h:
			acc += w_g[base + col] * h_state[col]
		g_proj[row] = acc

	var ranked: Array = []
	var max_logit := -INF
	var u_buf := PackedFloat32Array()
	u_buf.resize(u)
	var h2_buf := PackedFloat32Array()
	h2_buf.resize(d)

	for ci in candidates.size():
		var cand: Dictionary = candidates[ci]
		var fv: PackedFloat32Array = cand.features
		for row in u:
			var acc := g_proj[row]
			var base := row * a_dim
			for col in a_dim:
				acc += w_a[base + col] * fv[col]
			u_buf[row] = _silu(acc)

		for row in d:
			var acc := b_2[row]
			var base := row * u
			for col in u:
				acc += w_2[base + col] * u_buf[col]
			h2_buf[row] = _silu(acc)

		var out0 := b_out[0]
		var out1 := b_out[1]
		var out2 := b_out[2]
		var out3 := b_out[3]
		var o0_base := 0
		var o1_base := d
		var o2_base := 2 * d
		var o3_base := 3 * d
		for col in d:
			var hv := h2_buf[col]
			out0 += w_out[o0_base + col] * hv
			out1 += w_out[o1_base + col] * hv
			out2 += w_out[o2_base + col] * hv
			out3 += w_out[o3_base + col] * hv

		max_logit = maxf(max_logit, out0)
		ranked.append({
			"candidate_index": ci,
			"action": cand.action,
			"tile_id": cand.tile_id,
			"tile": cand.tile,
			"logit": out0,
			"q_points": out1 * NET_SCALE_POINTS,
			"p_ready": _sigmoid(out2),
			"p_dealin": _sigmoid(out3),
			"prob": 0.0,
			"meta": cand.meta,
			"features": fv,
		})

	var sum_exp := 0.0
	for item in ranked:
		var e := exp(clampf(float(item.logit) - max_logit, -40.0, 0.0))
		item.prob = e
		sum_exp += e
	if sum_exp > 0.0:
		for item in ranked:
			item.prob = float(item.prob) / sum_exp

	ranked.sort_custom(func(left: Dictionary, right: Dictionary) -> bool:
		if not is_equal_approx(float(left.logit), float(right.logit)):
			return float(left.logit) > float(right.logit)
		return int(left.candidate_index) < int(right.candidate_index)
	)

	return {
		"state": state,
		"candidates": candidates,
		"v_points": v_norm * NET_SCALE_POINTS,
		"ranked": ranked,
	}


func decide(view: Dictionary, explore: bool = false, temperature: float = 1.0, rng: RandomNumberGenerator = null) -> Dictionary:
	var prompt_id := int(view.get("choices", {}).get("prompt_id", -1))
	var eval := evaluate(view)
	var ranked: Array = eval.get("ranked", [])
	if ranked.is_empty():
		return {}
	# 永远优先立即胡牌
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


static func _silu(x: float) -> float:
	return x / (1.0 + exp(clampf(-x, -40.0, 40.0)))


static func _sigmoid(x: float) -> float:
	return 1.0 / (1.0 + exp(clampf(-x, -40.0, 40.0)))
