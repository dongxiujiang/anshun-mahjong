extends RefCounted
## 新手教学关卡进度持久化（纯本地 ConfigFile，不影响生涯战绩与权威规则）。

const DEFAULT_PATH := "user://dongxiu-tutorial-v1.cfg"

var _path: String
var completed := {}


func _init(path: String = DEFAULT_PATH) -> void:
	_path = path
	_load()


func is_completed(stage_id: String) -> bool:
	return completed.has(stage_id)


func mark_completed(stage_id: String) -> bool:
	if stage_id.is_empty():
		return false
	completed[stage_id] = true
	return _save()


func completed_ids() -> PackedStringArray:
	var out := PackedStringArray()
	for k in completed.keys():
		out.append(str(k))
	out.sort()
	return out


func completed_count(stage_ids: Array) -> int:
	var n := 0
	for sid in stage_ids:
		if completed.has(str(sid)):
			n += 1
	return n


func reset() -> void:
	completed.clear()
	_save()


func _load() -> void:
	completed.clear()
	var cfg := ConfigFile.new()
	if cfg.load(_path) != OK or int(cfg.get_value("format", "version", 0)) != 1:
		return
	var saved = cfg.get_value("tutorial", "completed", PackedStringArray())
	if saved is PackedStringArray or saved is Array:
		for item in saved:
			var sid := str(item)
			if not sid.is_empty():
				completed[sid] = true


func _save() -> bool:
	var cfg := ConfigFile.new()
	cfg.set_value("format", "version", 1)
	cfg.set_value("tutorial", "completed", completed_ids())
	var tmp := _path + ".tmp"
	if cfg.save(tmp) != OK:
		return false
	if DirAccess.rename_absolute(tmp, _path) != OK:
		DirAccess.remove_absolute(tmp)
		return false
	return true
