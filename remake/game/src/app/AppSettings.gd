extends RefCounted

const Room := preload("res://src/session/RoomSession.gd")
const TurnClock := preload("res://src/session/TurnClock.gd")
const Catalog := preload("res://src/domain/TileCatalog.gd")
const VoicePacks := preload("res://src/audio/VoicePacks.gd")
const TableTheme := preload("res://src/presentation/TableTheme.gd")
const AiPlayer := preload("res://src/ai/AiPlayer.gd")
const MotionConfig := preload("res://src/presentation/MotionConfig.gd")
const DEFAULT_AI_POOL := ["low", "medium", "speed", "defense", "aggressive"]
const CARE_PRESET := {
	"ui_scale": 2,
	"tile_skin": "clear",
	"clear_priority": true,
	"haptics": true,
	"reduce_motion": true,
}
const DEFAULTS := {
	"nickname": "牌友",
	"avatar": 1,
	"draw_style": "random",
	"suit_order": ["wan", "tiao", "tong"],
	"hand_priority": "multiple",
	"novice": false,
	"teaching_enabled": false,
	"smart_hints": true,
	"table_theme": TableTheme.RANDOM_TABLE,
	"tile_back": "jade",
	"tile_back_style": "legacy",
	"music": false,
	"microphone": false,
	"voice_enabled": true,
	"voice_pack": "luoxiaohei",
	"effects_enabled": true,
	"music_volume": 0.8,
	"voice_volume": 0.8,
	"effects_volume": 0.8,
	"microphone_gain": 0.8,
	"speaker_gain": 0.8,
	"difficulty": "medium",
	"seat_difficulties": [DEFAULT_AI_POOL, DEFAULT_AI_POOL, DEFAULT_AI_POOL, DEFAULT_AI_POOL],
	"quality": MotionConfig.DEFAULT_QUALITY,
	"directory_url": "",
	"update_manifest_url": "",
	"discard_seconds": int(TurnClock.DISCARD_MS / 1000.0),
	"response_seconds": int(TurnClock.RESPONSE_MS / 1000.0),
	"ui_scale": 0,
	"care_mode": false,
	"tile_skin": "classic",
	"clear_priority": false,
	"fps_cap": 60,
	"smart_fps": true,
	"haptics": true,
	"reduce_motion": false,
}

var _path: String
var transient:=false
var _profile := DEFAULTS.duplicate(true)
var _care_restore := {}
var _player_id := ""
var _ticket := {}
var _profile_complete := false


func _init(path: String = "user://dongxiu-preferences-v1.cfg") -> void:
	_path = path
	_profile.fps_cap = MotionConfig.default_fps_cap(DisplayServer.screen_get_refresh_rate())
	var saved := ConfigFile.new()
	if saved.load(path) == OK and saved.get_value("format", "version", 0) == 1:
		for key in DEFAULTS:
			var value = saved.get_value("profile", key, _profile[key])
			if key == "quality" and value in ["smooth", "detail"]:
				value = "soft_" + value
			if _valid(key, value):
				_profile[key] = value
		if saved.get_value("profile", "power_save", false) == true:
			_profile.fps_cap = 30
		if _profile.care_mode:
			_care_restore = care_snapshot(saved.get_value("private", "care_restore", {}), DEFAULTS)
		var identity = saved.get_value("private", "player_id", "")
		if identity is String and identity.length() == 64 and identity.is_valid_hex_number():
			_player_id = identity
		var ticket = saved.get_value("private", "resume", {})
		if ticket is Dictionary and _valid_ticket(ticket):
			_ticket = ticket
		var previously_set: bool = not _ticket.is_empty() or _profile.nickname != DEFAULTS.nickname or _profile.avatar != DEFAULTS.avatar
		_profile_complete = saved.get_value("format", "profile_complete", previously_set) == true
	if _player_id.is_empty():
		_ticket.clear()
		_player_id = Crypto.new().generate_random_bytes(32).hex_encode()
		_write(_profile, _ticket, _profile_complete, _care_restore)


func profile() -> Dictionary:
	return _profile.duplicate(true)


static func care_snapshot(values: Variant, fallback: Dictionary) -> Dictionary:
	var snapshot := {}
	for key in CARE_PRESET:
		var value: Variant = values.get(key) if values is Dictionary else null
		snapshot[key] = value if _valid(key, value) else fallback[key]
	return snapshot


func care_restore() -> Dictionary:
	return _care_restore.duplicate()


func player_id() -> String:
	return _player_id


func profile_complete() -> bool:
	return _profile_complete


func save_profile(nickname: String, avatar: int) -> bool:
	if not _valid("nickname", nickname) or not _valid("avatar", avatar):
		return false
	var next := _profile.duplicate(true)
	next.merge({"nickname": nickname, "avatar": avatar}, true)
	if not _write(next, _ticket, true, _care_restore):
		return false
	_profile = next
	_profile_complete = true
	return true


func update(changes: Dictionary, care_before: Dictionary = {}) -> bool:
	var next := _profile.duplicate(true)
	# Restore the original preferences before applying any explicit edits.
	if _profile.care_mode and changes.get("care_mode") is bool and not changes.care_mode:
		next.merge(_care_restore, true)
	for key in changes:
		if not key is String or not _valid(key, changes[key]):
			return false
		next[key] = changes[key]
	var restore := _care_restore
	if not next.care_mode:
		restore = {}
	elif not _profile.care_mode:
		restore = care_snapshot(care_before, _profile)
		next.merge(CARE_PRESET, true)
		if not care_before.is_empty():
			next.merge(changes, true)
	elif not care_before.is_empty():
		restore = care_snapshot(care_before, _care_restore)
	if not _write(next, _ticket, _profile_complete, restore):
		return false
	_profile = next.duplicate(true)
	_care_restore = restore
	return true


func remember_room(ticket: Dictionary) -> bool:
	if not _valid_ticket(ticket) or not _write(_profile, ticket, _profile_complete, _care_restore):
		return false
	_ticket = ticket.duplicate(true)
	return true


func remembered_room() -> Dictionary:
	return _ticket.duplicate(true)


func _write(profile_values: Dictionary, ticket: Dictionary, profile_complete: bool, care_restore_values: Dictionary) -> bool:
	if transient:return true
	if _player_id.is_empty():
		return false
	var file := ConfigFile.new()
	file.set_value("format", "version", 1)
	file.set_value("format", "profile_complete", profile_complete)
	for key in profile_values:
		file.set_value("profile", key, profile_values[key])
	file.set_value("private", "player_id", _player_id)
	file.set_value("private", "resume", ticket)
	if not care_restore_values.is_empty():
		file.set_value("private", "care_restore", care_restore_values)
	var temporary := _path + ".tmp"
	if file.save(temporary) != OK:
		return false
	if DirAccess.rename_absolute(temporary, _path) != OK:
		DirAccess.remove_absolute(temporary)
		return false
	return true


static func _valid(key: String, value) -> bool:
	match key:
		"nickname":
			return value is String and Room.is_valid_nickname(value)
		"avatar":
			return value is int and value in range(1, VoicePacks.ORDER.size()+1)
		"draw_style":
			return value in ["a", "b", "random"]
		"suit_order":
			return value is Array and value.size() == 3 and Catalog.SUITS.all(func(suit): return value.has(suit))
		"hand_priority":
			return value in ["multiple", "pattern"]
		"novice", "music", "microphone", "voice_enabled", "effects_enabled", "teaching_enabled", "smart_hints", \
		"care_mode", "clear_priority", "smart_fps", "haptics", "reduce_motion":
			return value is bool
		"ui_scale":
			return value is int and value in [0, 1, 2]
		"tile_skin":
			return value is String and value in ["classic", "clear", "colorblind"]
		"fps_cap":
			return value is int and value > 0
		"quality":
			return value is String and MotionConfig.QUALITY_LABELS.has(value)
		"table_theme":
			return value is String and value in TableTheme.TABLE_OPTION_ORDER
		"tile_back":
			return value is String and TableTheme.TILE_BACKS.has(value)
		"tile_back_style":
			return value is String and TableTheme.TILE_BACK_STYLES.has(value)
		"music_volume", "voice_volume", "effects_volume", "microphone_gain", "speaker_gain":
			return typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(value)) and value >= 0.0 and value <= 1.0
		"voice_pack":
			return value is String and VoicePacks.ORDER.has(value)
		"difficulty":
			return value is String and value in AiPlayer.DIFFICULTIES
		"seat_difficulties":
			return AiPlayer.valid_seat_difficulties(value)
		"directory_url", "update_manifest_url":
			return value is String and value.length() <= 320
		"discard_seconds", "response_seconds":
			return value is int and value >= 1 and value <= 120
	return false


static func _valid_ticket(ticket: Dictionary) -> bool:
	if ticket.is_empty():
		return true
	for key in ["room_instance_id", "room_number", "member_token", "address", "mode"]:
		if not ticket.get(key) is String or ticket[key].is_empty():
			return false
	if ticket.has("directory_url") and not _valid("directory_url", ticket.directory_url):
		return false
	var port = ticket.get("port")
	return ticket.mode == "online" and port is int and port > 0 and port <= 65535
