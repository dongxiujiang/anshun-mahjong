extends SceneTree

const Main = preload("res://scenes/Main.tscn")
const Settings = preload("res://src/app/AppSettings.gd")
const Client = preload("res://src/network/GameClient.gd")
const AudioRetirement = preload("res://tests/AudioRetirement.gd")
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL menu reuse: ", label)

func _run() -> void:
	var folder := "user://menu-reuse-" + str(Time.get_ticks_usec())
	DirAccess.make_dir_absolute(folder)
	var path := folder.path_join("profile.cfg")
	var app = Main.instantiate()
	app.table_play_only = true
	app._settings = Settings.new(path)
	app._settings.save_profile("复用牌友", 1)
	app._settings.update({"directory_url": "http://127.0.0.1:1"})
	root.add_child(app)
	await process_frame
	var lobby: Control = app._frame
	app._open_settings()
	var settings = app._room_settings_panel
	settings._fields.voice_pack.select(3)
	settings.tabs.current_tab = 1
	app._close_settings()
	check(app._frame == lobby, "returning to the lobby keeps the prepared controls in the tree")
	app._set_status("最新界面状态")
	app._open_settings()
	check(app._status.text == app._status_text, "the restored page shows current status instead of its previous message")
	check(app._room_settings_panel == settings and settings.tabs.current_tab == 0,
		"immediate reopen retains the settings page and resets its active tab")
	check(settings.values().voice_pack == app._settings.profile().voice_pack,
		"cancelled settings edits do not return as saved values")
	for frame in 30: await process_frame
	check(app._frame.is_visible_in_tree() and app._frame.mouse_behavior_recursive == Control.MOUSE_BEHAVIOR_INHERITED,
		"the old close animation cannot hide or disable the reopened settings page")
	app._close_settings()
	app._open_career()
	check(not settings.can_process(), "interrupting the close animation also disables the hidden settings page")
	app._show("connect")
	app._open_profile_from_lobby()
	var editor = app._profile_setup
	editor._nickname.text = "未保存"
	editor._picker._cards[5].pressed.emit()
	editor.cancelled.emit()
	check(not editor.can_process(), "a hidden retained profile cannot handle back keys or keep animations running")
	app._progress.stats.streak = 3
	app._show("connect")
	check(app._lobby_identity.text.contains("3连胜"), "retained lobby identity reflects updated progress")
	app._open_profile_from_lobby()
	await process_frame
	check(app._profile_setup == editor and editor._nickname.text == "复用牌友" and editor._picker.selected_id == 1,
		"reopening the retained profile discards cancelled name and portrait edits")
	check(root.gui_get_focus_owner() == editor._picker._cards[0], "reopening the profile restores focus to its selected portrait")
	editor.cancelled.emit()
	for frame in 30: await process_frame
	var nodes := get_node_count()
	for repeat in 6:
		app._open_settings()
		app._close_settings()
		for frame in 30: await process_frame
	check(get_node_count() == nodes, "repeated page changes retire their shades without accumulating nodes")
	app._choose_mode("solo")
	var table_insets: Vector4 = app._table._safe_insets
	app._open_settings()
	check(app._room_settings_panel == settings and not settings._profile_button.is_visible_in_tree(),
		"the retained settings page applies the current room's profile restrictions")
	check(app._table._safe_insets == table_insets, "the settings overlay keeps the live table framing")
	var panel_id: int = settings.get_instance_id()
	for pair in [["carved", "soft_smooth"], ["legacy", "soft_detail"], ["carved", "soft_detail"], ["legacy", "soft_smooth"]]:
		var style: String = pair[0]
		var quality: String = pair[1]
		var values: Dictionary = app._room_settings_panel.values()
		values.tile_back_style = style
		values.quality = quality
		app._room_settings_panel.saved.emit(values)
		app._open_settings()
		var skin: Theme = app._page_panel.theme
		check(app._room_settings_panel.get_instance_id() == panel_id and app._room_settings_panel.values().tile_back_style == style,
			"changing the tile back reuses the controls and shows the saved style: " + style)
		check(skin.get_meta("soft_finish", "") == quality and app._page_panel.get_theme_stylebox("panel").shadow_size == (12 if quality == "soft_detail" else 0),
			"the retained panel applies the saved soft finish and its shadow level")
	app._close_settings()
	await app._back_home()
	app._open_profile_from_lobby()
	app._profile_setup._nickname.text = "改名验收"
	app._profile_setup._submit()
	check(app._screen == "connect" and app._settings.profile().nickname == "改名验收",
		"after opening in-game settings and leaving, a direct lobby profile save still works")
	var server := Client.new()
	root.add_child(server)
	check(server.start_server("2841", 0, {"require_start":true}), "independent online authority starts for saved-name check")
	app._mode = "online"
	app._join_endpoint({"host":"127.0.0.1","port":server.local_port,"number":"2841"})
	for frame in 300:
		if not app._view.is_empty(): break
		await process_frame
		OS.delay_msec(1)
	check(not app._view.is_empty() and app._view.room.seats[int(app._view.seat)].nickname == "改名验收",
		"the saved lobby name reaches the real online authority and returned room snapshot")
	server._reset()
	server.free()
	await AudioRetirement.release_app(app, self)
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(folder)
	print("Menu reuse: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
