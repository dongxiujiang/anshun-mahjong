extends SceneTree
const Art = preload("res://src/presentation/TileArt.gd")
const Table = preload("res://src/presentation/TableView.gd")
const Settings = preload("res://src/app/AppSettings.gd")
const SettingsPanel = preload("res://src/app/SettingsPanel.gd")
const MotionConfig = preload("res://src/presentation/MotionConfig.gd")
const Main = preload("res://scenes/Main.tscn")
const AudioRetirement = preload("res://tests/AudioRetirement.gd")
var checks := 0
var failures := 0
func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL render: ", message)
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	Art.apply_quality("smooth")
	Art.material(true)
	var materials = [Art._visible_material, Art._hidden_material, Art._match_highlight_material, Art._chicken_glow_material, Art._hint_glow_material]
	var params = []
	for mat in materials:
		params.append([mat.get_shader_parameter("green"), mat.get_shader_parameter("ivory"), mat.get_shader_parameter("glow_amount")])
		check(mat.shader == Art.RESIN_SMOOTH, "smooth shader after lazy initialization")
	Art.apply_quality("detail")
	for i in materials.size():
		var mat = materials[i]
		check(mat.shader == Art.RESIN, "detail shader")
		check([mat.get_shader_parameter("green"), mat.get_shader_parameter("ivory"), mat.get_shader_parameter("glow_amount")] == params[i], "parameters preserved")
	Art.apply_quality("smooth")
	for i in materials.size():
		check(materials[i].shader == Art.RESIN_SMOOTH and [materials[i].get_shader_parameter("green"), materials[i].get_shader_parameter("ivory"), materials[i].get_shader_parameter("glow_amount")] == params[i], "smooth parameters preserved")
	var table = Table.new(false)
	root.add_child(table)
	await process_frame
	check(table.get_children().all(func(child): return not child is ReflectionProbe), "no reflection probe")
	check(table._key_light.directional_shadow_max_distance <= 45.0, "shadow distance")
	for zone in ["wall", "discard", "hand", "meld", "chicken"]:
		table._place(999, "wan1", Transform3D.IDENTITY, zone, false)
		var expected = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if zone in ["wall", "discard"] else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		check(table.tiles[999].cast_shadow == expected, "shadow for " + zone)
	table.queue_free()
	await process_frame
	var path = "user://render-optimization-%d.cfg" % Time.get_ticks_usec()
	var settings = Settings.new(path)
	check(settings.update({"quality_manual": true}), "save quality preference")
	var legacy := ConfigFile.new()
	legacy.load(path)
	legacy.set_value("profile", "power_save", true)
	legacy.save(path)
	var loaded = Settings.new(path)
	check(loaded.profile().fps_cap == 30 and loaded.profile().quality_manual, "legacy power saving migrates to 30 FPS")
	check(not loaded.update({"quality_manual": "yes"}), "reject invalid boolean settings")
	var panel = SettingsPanel.new()
	root.add_child(panel)
	panel.build(loaded.profile(), true)
	check(panel.values().fps_cap == 30 and not panel._fields.has("power_save"), "one frame-rate setting")
	panel._scale_buttons[1].button_pressed = true
	panel._scale_buttons[1].pressed.emit()
	panel._fields.tile_skin.select(2)
	panel._fields.haptics.button_pressed = false
	var original: Dictionary = panel.values()
	for cycle in 3:
		panel._fields.care_mode.button_pressed = true
		var care: Dictionary = panel.values()
		check(Settings.CARE_PRESET.keys().all(func(key): return care[key] == Settings.CARE_PRESET[key]),
			"care toggle previews all five preferences")
		panel._fields.care_mode.button_pressed = false
		check(panel.values() == original, "disabling care restores the exact previous draft")
	panel.queue_free()
	await process_frame
	var app = Main.instantiate()
	app._settings = loaded
	root.add_child(app)
	await process_frame
	app._apply_quality("smooth")
	check(app._board_world.msaa_3d == Viewport.MSAA_DISABLED and app._table.camera.environment.reflected_light_source == Environment.REFLECTION_SOURCE_DISABLED, "smooth disables msaa and bg reflection")
	app._apply_quality("detail")
	check(app._board_world.msaa_3d == Viewport.MSAA_2X and app._table.camera.environment.reflected_light_source == Environment.REFLECTION_SOURCE_BG, "detail enables 2x msaa and bg reflection")
	loaded.update({"quality": "detail", "quality_manual": false, "fps_cap": 60})
	var low = [25.0, 28.0, 26.0, 29.0, 27.0, 28.0]
	check(app._evaluate_auto_quality(low, true) and loaded.profile().quality == "smooth", "low fps downgrade")
	loaded.update({"quality": "detail", "quality_manual": true})
	check(not app._evaluate_auto_quality(low, true) and loaded.profile().quality == "detail", "manual quality retained")
	loaded.update({"quality_manual": false})
	check(not app._evaluate_auto_quality([58.0, 60.0, 59.0, 60.0, 58.0, 60.0], true), "healthy fps retained")
	check(not app._evaluate_auto_quality(low, false), "desktop retained")
	loaded.update({"fps_cap": 30})
	check(not app._evaluate_auto_quality(low, true), "power saving does not trigger downgrade")
	app._apply_display_preferences(loaded.profile())
	check(Engine.max_fps == 30, "power saving limits fps")
	loaded.update({"fps_cap": 90})
	app._apply_display_preferences(loaded.profile())
	check(Engine.max_fps == 90, "active frame rate uses the chosen cap")
	check(MotionConfig.available_fps_caps(59.94) == [30, 60] and MotionConfig.available_fps_caps(90.0) == [30, 60, 90]
		and MotionConfig.available_fps_caps(24.0).is_empty(), "cap choices follow the refresh rate")
	app._screen = "play"
	var start: int = app._last_frame_activity
	app._update_smart_fps(start + 1999)
	check(Engine.max_fps == 90, "idle period must reach two seconds")
	app._update_smart_fps(start + 2000)
	check(Engine.max_fps == 30, "two idle seconds lower the cap to 30")
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	app._input(touch)
	check(Engine.max_fps == 90, "touch immediately restores the active cap")
	app._update_smart_fps(app._last_frame_activity + 2001)
	check(Engine.max_fps == 90, "a held touch prevents idle throttling")
	touch.pressed = false
	app._input(touch)
	app._update_smart_fps(app._last_frame_activity + 2000)
	check(Engine.max_fps == 30, "released touch starts a new idle period")
	app._transition.active = true
	app._update_smart_fps(app._last_frame_activity + 2001)
	check(Engine.max_fps == 90, "active table animation restores the chosen cap")
	app._transition.active = false
	for screen in ["play", "settlement"]:
		app._show(screen)
		app._keyboard_focus_changed(null)
		app._last_frame_activity = Time.get_ticks_msec() - 2001
		await process_frame
		await process_frame
		check(app.is_processing() and Engine.max_fps == 30, screen + " idles through the real frame loop without keyboard focus")
		app._input(touch)
		check(Engine.max_fps == 90, screen + " wakes on input")
	app._apply_quality("soft_detail")
	app._apply_performance(90, false, true)
	check(app._table.quality == "soft_detail" and app._table._rim_light.visible
		and Art.material(true).shader == Art.RESIN and not MotionConfig.value("fx", "ripple_enabled"),
		"clear priority preserves the selected tier and preserves engraving and suppresses decorative effects")
	app._update_smart_fps(app._last_frame_activity + 2000)
	check(Engine.max_fps == 90, "disabling smart FPS holds the selected cap")
	app._apply_performance(90, true, false)
	check(app._table._rim_light.visible and Art.material(true).shader == Art.RESIN and MotionConfig.is_soft("soft_detail"), "disabling clear priority restores the chosen finish")
	var modal: float = MotionConfig.value("panel", "modal_in_duration")
	var discard: float = MotionConfig.value("tile", "discard_duration")
	app._apply_accessibility(false, true)
	check(not app._haptics_enabled and not app._clock_face._spec.urgent_pulse_hz
		and not MotionConfig.value("player_badge", "turn_pulse_enabled") and not MotionConfig.value("action_button", "win_pulse_enabled"),
		"reduce motion stops the clock, player and win pulses at the same quality")
	check(MotionConfig.value("panel", "modal_in_duration") < modal and MotionConfig.value("tile", "discard_duration") == discard,
		"reduce motion shortens modal entry while preserving table pacing")
	app._apply_accessibility(true, false)
	check(app._haptics_enabled and app._clock_face._spec.urgent_pulse_hz > 0.0
		and MotionConfig.value("panel", "modal_in_duration") == modal, "re-enabling motion restores the current preset")
	await AudioRetirement.release_app(app, self)
	Engine.max_fps = 0
	DirAccess.remove_absolute(path)
	print("Render optimization: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)

