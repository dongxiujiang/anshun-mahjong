extends "res://src/ai/AiStylePolicy.gd"
## 以当前查看者的脱敏快照和权威选项计算一次操作。

const MASTER_POLICY := preload("res://src/ai/MasterPolicy.gd")
const NOVICE_POLICY := preload("res://src/ai/NovicePolicy.gd")

const STYLE_KEYS := ["low", "medium", "speed", "defense", "aggressive", "high", "pro"]
const DIFFICULTIES := ["low", "medium", "speed", "defense", "aggressive", "high", "pro", "mixed"]
const OPTION_ORDER := ["low", "medium", "speed", "defense", "aggressive", "high", "pro", "mixed"]
const DISPLAY_NAMES := {
	"low": "闲茶客",
	"medium": "老牌友",
	"speed": "快手",
	"defense": "铁壁",
	"aggressive": "豪客",
	"high": "大师",
	"pro": "职业",
	"mixed": "百变桌",
}
const OPTION_LABELS := {
	"low": "闲茶客（新手）",
	"medium": "老牌友（均衡）",
	"speed": "快手（极速听胡）",
	"defense": "铁壁（稳守避炮）",
	"aggressive": "豪客（搏大重攻）",
	"high": "大师（自学习AI）",
	"pro": "职业（职业级AI）",
	"mixed": "百变牌桌（随机性格）",
}
const MASTER_MODEL_PATH := "res://assets/ai/master_policy_v1.bin"
const PRO_MODEL_PATH := "res://assets/ai/pro_policy_v2.bin"

static var _master_policy: MASTER_POLICY = null
static var _master_checked := false
static var _master_mutex := Mutex.new()
static var _pro_policy: MASTER_POLICY = null
static var _pro_checked := false
static var _pro_mutex := Mutex.new()


## 返回人格/难度的中文展示名。
static func display_name(difficulty: String) -> String:
	return DISPLAY_NAMES.get(difficulty, difficulty)


## 返回设置界面下拉框展示用的中文风格标签列表（与 OPTION_ORDER 对齐）。
static func option_labels() -> Array[String]:
	var labels: Array[String] = []
	for key in OPTION_ORDER:
		labels.append(str(OPTION_LABELS.get(key, key)))
	return labels


## 按房间配置与座位号（或 ai_id）解析具体 AI 性格；mixed 模式下按房间 ID 确定性洗牌分配。
static func seat_difficulty(room_difficulty: String, seat_or_ai_id: int, room_instance_id: String = "") -> String:
	if room_difficulty != "mixed":
		return room_difficulty if room_difficulty in STYLE_KEYS else "medium"
	var pool := STYLE_KEYS.duplicate()
	var rng := RandomNumberGenerator.new()
	rng.seed = int((room_instance_id + "|mixed-styles").hash())
	for i in range(pool.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: String = pool[i]
		pool[i] = pool[j]
		pool[j] = tmp
	return str(pool[posmod(seat_or_ai_id, pool.size())])


## 线程安全地懒加载大师自学习神经网络权重；权重文件不存在时自动回退传统策略。
static func master_policy() -> MASTER_POLICY:
	_master_mutex.lock()
	if not _master_checked:
		_master_checked = true
		if FileAccess.file_exists(MASTER_MODEL_PATH):
			var candidate := MASTER_POLICY.new()
			if candidate.load_binary(MASTER_MODEL_PATH):
				_master_policy = candidate
	var result := _master_policy
	_master_mutex.unlock()
	return result


static func has_master_policy() -> bool:
	var pol := master_policy()
	return pol != null and pol.loaded


static func set_master_policy_for_test(policy: MASTER_POLICY) -> void:
	_master_mutex.lock()
	_master_policy = policy
	_master_checked = true
	_master_mutex.unlock()


static func pro_policy() -> MASTER_POLICY:
	_pro_mutex.lock()
	if not _pro_checked:
		_pro_checked = true
		if FileAccess.file_exists(PRO_MODEL_PATH):
			var candidate := MASTER_POLICY.new()
			if candidate.load_binary(PRO_MODEL_PATH):
				_pro_policy = candidate
	var result := _pro_policy
	_pro_mutex.unlock()
	return result


static func has_pro_policy() -> bool:
	var pol := pro_policy()
	return pol != null and pol.loaded


static func set_pro_policy_for_test(policy: MASTER_POLICY) -> void:
	_pro_mutex.lock()
	_pro_policy = policy
	_pro_checked = true
	_pro_mutex.unlock()


static func reset_pro_policy_cache() -> void:
	_pro_mutex.lock()
	_pro_policy = null
	_pro_checked = false
	_pro_mutex.unlock()


static func reset_master_policy_cache() -> void:
	_master_mutex.lock()
	_master_policy = null
	_master_checked = false
	_master_mutex.unlock()


func _init(difficulty: String = "medium") -> void:
	super(difficulty)


static func decide(view: Dictionary, difficulty: String) -> Dictionary:
	var legal: Dictionary = view.get("choices", {})
	if legal.is_empty() or difficulty not in DIFFICULTIES:
		return {}
	var effective := seat_difficulty(difficulty, int(view.get("viewer_seat", 0))) if difficulty == "mixed" else difficulty
	var actions: Array = legal.actions
	var selected: Dictionary
	if "self_win" in actions:
		selected = {"action": "self_win", "tile_id": -1}
	elif "win" in actions:
		selected = {"action": "win", "tile_id": legal.tile_id}
	elif actions == ["pass"]:
		selected = {"action": "pass", "tile_id": legal.get("tile_id", -1)}
	elif effective in ["high", "pro"]:
		var master := pro_policy() if effective == "pro" else master_policy()
		if (master == null or not master.loaded) and effective == "pro":
			master = master_policy()
		if master != null and master.loaded:
			var picked := master.decide(view, false)
			if not picked.is_empty():
				return {"action": picked.action, "tile_id": picked.tile_id, "prompt_id": legal.prompt_id}
		var observation := Observation.new(view)
		var policy = new("high")
		selected = {"action": policy._decide_response(observation), "tile_id": legal.tile_id} if view.phase == "response" else policy._decide_turn(observation)
	elif effective == "low":
		selected = NOVICE_POLICY.new().choose(view)
	else:
		var observation := Observation.new(view)
		var policy = new(effective)
		if view.phase == "response":
			var action: String = policy._decide_response(observation)
			selected = {"action": action, "tile_id": legal.tile_id}
		else:
			selected = policy._decide_turn(observation)
	if not selected.is_empty():
		selected["prompt_id"] = legal.prompt_id
	return selected
