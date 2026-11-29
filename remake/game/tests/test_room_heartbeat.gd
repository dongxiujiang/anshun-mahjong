extends "res://src/network/RoomServer.gd"

class HeartbeatService extends RefCounted:
	func discovery_info() -> Dictionary:
		return {"number":"4291","players":1}
	func directory_auth_state() -> Dictionary:
		return {"room_instance_id":"test-room"}

var closed_for_test := false

func _initialize() -> void:
	_run.call_deferred()

func _close() -> void:
	closed_for_test = true

func _run() -> void:
	_status_path = ProjectSettings.globalize_path("user://heartbeat-retry-%d" % Time.get_ticks_usec())
	_service = HeartbeatService.new()
	# An existing directory forces replacement to fail without changing OS permissions.
	assert(DirAccess.make_dir_absolute(_status_path) == OK)
	_heartbeat()
	var failed := closed_for_test or _closing or not _last_info.is_empty()
	assert(DirAccess.remove_absolute(_status_path) == OK)
	_heartbeat()
	failed = failed or closed_for_test or _last_info.is_empty() or not FileAccess.file_exists(_status_path)
	if FileAccess.file_exists(_status_path):
		var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_status_path))
		failed = failed or saved.get("number") != "4291"
		DirAccess.remove_absolute(_status_path)
	if FileAccess.file_exists(_status_path+".tmp"): DirAccess.remove_absolute(_status_path+".tmp")
	print("Room heartbeat replacement retry tests ", "failed" if failed else "passed")
	quit(1 if failed else 0)
