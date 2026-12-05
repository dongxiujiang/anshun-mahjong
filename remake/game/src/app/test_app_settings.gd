extends SceneTree

const Settings := preload("res://src/app/AppSettings.gd")

var _failures := 0


func _initialize() -> void:
	var directory := "user://preferences-test-" + Crypto.new().generate_random_bytes(8).hex_encode()
	_check(DirAccess.make_dir_absolute(directory) == OK)
	var path := directory.path_join("settings.cfg")
	var settings := Settings.new(path)
	var defaults := settings.profile()
	var identity := settings.player_id()
	_check(identity.length() == 64)
	_check(not settings.profile_complete() and not Settings.new(path).profile_complete())
	_check(defaults.draw_style == "a" and defaults.suit_order == ["wan", "tiao", "tong"])
	_check(defaults.hand_priority == "multiple" and not defaults.novice and not defaults.music and not defaults.microphone)
	_check(not settings.update({"nickname": "太长的昵称不得截断", "avatar": 3}))
	_check(not settings.update({"suit_order": ["tong", "tong", "wan"]}))
	_check(not settings.update({"difficulty": "unknown"}))
	_check(settings.profile() == defaults)
	_check(settings.update({"nickname": "晚风1", "difficulty": "high", "suit_order": ["tong", "tiao", "wan"], "draw_style": "random", "novice": true}))
	for style in ["speed", "defense", "aggressive", "pro", "mixed"]:
		_check(settings.update({"difficulty": style}) and Settings.new(path).profile().difficulty == style)
	_check(settings.profile().seat_difficulties == [[], [], [], []])
	var custom_pools := [["low", "pro"], [], ["defense"], ["medium", "speed", "high"]]
	_check(settings.update({"seat_difficulties": custom_pools}) and Settings.new(path).profile().seat_difficulties == custom_pools)
	_check(not settings.update({"seat_difficulties": [["bad"], [], [], []]}))
	_check(not settings.update({"seat_difficulties": [["mixed"], [], [], []]}))
	_check(not settings.update({"seat_difficulties": [["pro", "pro"], [], [], []]}))
	_check(not settings.update({"seat_difficulties": [[], []]}))
	_check(settings.update({"difficulty": "high"}))
	_check(not settings.profile_complete() and not settings.save_profile("错误!", 5))
	var ticket := {"room_instance_id": "room-instance", "room_number": "0042", "address": "127.0.0.1",
		"port": 7600, "mode": "online", "member_token": "local-ticket"}
	_check(settings.remember_room(ticket))
	var reopened := Settings.new(path)
	_check(reopened.player_id() == identity and reopened.remembered_room() == ticket)
	_check(not reopened.profile_complete() and reopened.save_profile("晚风1", 5))
	_check(Settings.new(path).profile_complete() and Settings.new(path).remembered_room() == ticket)
	_check(reopened.profile().nickname == "晚风1" and reopened.profile().difficulty == "high")
	_check(reopened.profile().suit_order == ["tong", "tiao", "wan"] and reopened.profile().novice)
	_check(reopened.remember_room({}) and Settings.new(path).remembered_room().is_empty())
	var accessibility_defaults := {"ui_scale": 0, "care_mode": false, "tile_skin": "classic", "clear_priority": false,
		"fps_cap": 60, "smart_fps": true, "haptics": true, "reduce_motion": false}
	var changed := {"ui_scale": 2, "care_mode": false, "tile_skin": "colorblind", "clear_priority": true,
		"fps_cap": 120, "smart_fps": false, "haptics": false, "reduce_motion": true}
	_check(accessibility_defaults.keys().all(func(key): return defaults[key] == accessibility_defaults[key]))
	_check(reopened.update(changed))
	var saved := Settings.new(path).profile()
	_check(changed.keys().all(func(key): return saved[key] == changed[key]))
	for invalid in [{"ui_scale": 3}, {"ui_scale": 1.0}, {"care_mode": 1}, {"tile_skin": "unknown"}, {"clear_priority": 1},
			{"fps_cap": 59}, {"fps_cap": 60.0}, {"smart_fps": 0}, {"haptics": "true"}, {"reduce_motion": 0}]:
		_check(not reopened.update(invalid))
	_check(reopened.profile() == saved)
	var old := ConfigFile.new()
	_check(old.load(path) == OK)
	old.erase_section_key("format", "profile_complete")
	for key in accessibility_defaults:
		old.erase_section_key("profile", key)
	_check(old.save(path) == OK)
	var legacy := Settings.new(path)
	_check(legacy.profile_complete() and legacy.player_id() == identity)
	_check(legacy.profile().nickname == "晚风1" and legacy.profile().difficulty == "high")
	var migrated := legacy.profile()
	_check(accessibility_defaults.keys().all(func(key): return migrated[key] == accessibility_defaults[key]))
	var before_care := {"ui_scale": 1, "tile_skin": "colorblind", "clear_priority": false,
		"haptics": false, "reduce_motion": false}
	_check(legacy.update(before_care))
	for cycle in 3:
		_check(legacy.update({"care_mode": true}, before_care if cycle == 0 else {}))
		_check(Settings.CARE_PRESET.keys().all(func(key): return legacy.profile()[key] == Settings.CARE_PRESET[key]))
		_check(legacy.care_restore() == before_care and legacy.remember_room(ticket))
		legacy = Settings.new(path)
		_check(legacy.profile().care_mode and legacy.care_restore() == before_care and legacy.remembered_room() == ticket)
		_check(legacy.update({"haptics": false, "smart_fps": false}) and legacy.save_profile("晚风1", 5))
		legacy = Settings.new(path)
		_check(legacy.update({"care_mode": false}))
		_check(before_care.keys().all(func(key): return legacy.profile()[key] == before_care[key]))
		_check(legacy.care_restore().is_empty() and not legacy.profile().smart_fps and legacy.player_id() == identity)
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(directory)
	print("AppSettings test failures: %d" % _failures)
	quit(_failures)


func _check(condition: bool) -> void:
	if condition:
		return
	_failures += 1
	push_error("AppSettings assertion failed")
