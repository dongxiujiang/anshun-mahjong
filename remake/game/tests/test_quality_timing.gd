extends SceneTree
const Motion = preload("res://src/presentation/MotionConfig.gd")
const Reveal = preload("res://src/app/FlipChickenReveal.gd")
const Table = preload("res://src/presentation/TableView.gd")
const Transition = preload("res://src/presentation/TableTransition.gd")
const ActionButton = preload("res://src/app/TableActionButton.gd")
const UI = preload("res://src/app/AppTheme.gd")
var checks := 0
var failures := 0
func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL quality timing: ", message)
func _initialize() -> void: _run.call_deferred()
func _run() -> void:
	for category in Motion.PRESETS.smooth:
		var smooth: Dictionary = Motion.section(category, "smooth")
		var detail: Dictionary = Motion.section(category, "detail")
		for key in smooth:
			if "duration" in key or "stagger" in key or key.ends_with("_in") or key.ends_with("_out") or key == "warmup_frames":
				check(smooth[key] == detail[key], "%s.%s has one timeline for all quality modes" % [category, key])
	for quality in Motion.PRESETS.keys() + Motion.QUALITY_LABELS.keys():
		Motion.set_quality(quality)
		var button := ActionButton.new()
		button.configure("kong", "杠", func(): pass)
		root.add_child(button)
		button.apply_quality(quality)
		check(button.get_combined_minimum_size() == Vector2(90, 90) and button._has_point(Vector2(45, 45)) and not button._has_point(Vector2.ZERO), "switching artwork preserves the action footprint and hit shape")
		var menu := UI.menu_theme()
		check(is_equal_approx(menu.get_stylebox("normal", "PrimaryButton").get_margin(SIDE_LEFT), 12.0), "menu art retains the existing text inset")
		var primary := menu.get_stylebox("normal", "PrimaryButton") as StyleBoxFlat
		check(primary != null and primary.bg_color == Color("#e5b459") and menu.get_color("font_color", "PrimaryButton").get_luminance() < 0.15, "gold primary and dark text in every quality")
		if Motion.is_soft(quality):
			check(menu.get_stylebox("normal", "Button") is StyleBoxTexture, "custom artwork is used by ordinary buttons")
			check(Motion.value("fx", "win_particles", -1, quality) == 0, "new visual feedback bypasses legacy particles")
		button.queue_free()
		for category in Motion.PRESETS.smooth:
			var spec := Motion.section(category)
			var original: Dictionary = Motion.PRESETS[Motion.normalize_quality(quality)][category]
			check(spec == Motion.section(category, quality), "new and existing controls share " + quality + "/" + category)
			if Motion.is_soft(quality):
				check(spec != original, "soft art direction in " + quality + "/" + category)
				for key in original:
					if "duration" in key or "stagger" in key or key.ends_with("_in") or key.ends_with("_out") or key == "warmup_frames":
						check(spec[key] == original[key], "same timing for " + quality + "/" + key)
		var reveal := Reveal.new()
		root.add_child(reveal)
		var finished := []
		reveal.finished.connect(func(key): finished.append(key))
		check(reveal.present(quality, {"flip_tile": "tiao2", "winners": [1], "self_draw": true}, []), "start legal flip reveal")
		reveal._tween.pause()
		reveal._tween.custom_step(0.49)
		check(reveal._flip_tile_box.visible, "same face reveal time in " + quality)
		reveal._tween.custom_step(1.50)
		check(reveal.visible and finished.is_empty(), "no early settlement before two seconds in " + quality)
		reveal._tween.custom_step(0.02)
		check(not reveal.visible and finished == [quality], "automatic settlement at two seconds in " + quality)
		reveal.queue_free()
		var table := Table.new(false)
		var transition := Transition.new()
		root.add_child(table)
		root.add_child(transition)
		table.apply_quality(quality)
		var tier := Motion.normalize_quality(quality)
		var classic_energy := float(Table.TableTheme.table_data("jade_classic").key_energy) * (0.88 if tier == "detail" else 1.0)
		var expected_energy := classic_energy * (0.72 if quality.begins_with("soft_") else 1.0)
		check(is_equal_approx(table._key_light.light_energy, expected_energy), "preset controls the key light in " + quality)
		table.apply_theme("plum_lacquer", "celadon")
		check(table.quality == quality and table._key_light.shadow_enabled == (tier == "detail"), "changing the table retains the chosen lighting and shadow tier")
		table.apply_theme("jade_classic", "jade")
		table.apply_quality(tier)
		check(is_equal_approx(table._key_light.light_energy,classic_energy), "returning to a classic preset restores its lighting")
		transition.begin(table, [], 1)
		transition._rendered = true
		transition._warmup_left = 0
		transition._process(0.30)
		check(not transition.active, "a slow rendered frame catches up without stretching the shared transition duration")
		transition.queue_free()
		table.queue_free()
		await process_frame
	Motion.set_quality("detail")
	print("Quality timing: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
