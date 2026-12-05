extends Control

signal stay_requested
signal leave_requested

const UI := preload("res://src/app/AppTheme.gd")

var panel := PanelContainer.new()
var shade := ColorRect.new()


func dismiss() -> void:
	mouse_behavior_recursive = MOUSE_BEHAVIOR_DISABLED
	focus_behavior_recursive = FOCUS_BEHAVIOR_DISABLED
	UI.MotionFX.animate_modal_out(panel, shade, queue_free)


static func build(app) -> void:
	var overlay = new()
	overlay.theme = app.MainLobbyBuilder.menu_theme(app._ui_scale_level)
	overlay.stay_requested.connect(app._dismiss_leave)
	overlay.leave_requested.connect(func():
		app._dismiss_leave()
		app._back_home())
	app._leave_overlay = overlay
	app.add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade: ColorRect = overlay.shade
	shade.color = Color.BLACK
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel: PanelContainer = overlay.panel
	panel.add_theme_stylebox_override("panel", UI.elevated_card(UI.PANEL, 16, 18, UI.GOLD_BORDER, 1,
		10 if UI.MotionFX.MotionConfig.value("panel", "shadow_enabled") else 0))
	center.add_child(panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 20)
	panel.add_child(content)
	var title := UI.label("要离开房间吗？" if app._screen == "settlement" else "要离开本局吗？", 38)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(title)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 28)
	content.add_child(actions)
	var stay := UI.button("继续游戏", overlay.stay_requested.emit, true)
	var leave := UI.button("确认离开", overlay.leave_requested.emit)
	stay.custom_minimum_size = Vector2(196, 114)
	leave.custom_minimum_size = Vector2(196, 86)
	leave.add_theme_stylebox_override("normal", UI.card(Color("#60282e"), 13, 13, Color("#c67c7e"), 1))
	leave.add_theme_stylebox_override("hover", UI.card(Color("#78353b"), 13, 13, Color("#e8a4a4"), 1))
	leave.add_theme_stylebox_override("pressed", UI.card(Color("#4e2026"), 13, 13, Color("#c67c7e"), 1))
	for button in [stay, leave]:
		button.add_theme_font_size_override("font_size", 27)
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		actions.add_child(button)
		button.focus_neighbor_top = button.get_path()
		button.focus_neighbor_bottom = button.get_path()
	for pair in [[stay, leave], [leave, stay]]:
		pair[0].focus_next = pair[1].get_path()
		pair[0].focus_previous = pair[1].get_path()
		pair[0].focus_neighbor_left = pair[1].get_path()
		pair[0].focus_neighbor_right = pair[1].get_path()
	UI.apply_control_scale(overlay, UI.scale_factor(app._ui_scale_level))
	UI.MotionFX.animate_modal_in(panel, shade)
	stay.grab_focus()
	app._register_modal(overlay,"leave")


