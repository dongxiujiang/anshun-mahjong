extends VBoxContainer

const UI := preload("res://src/app/AppTheme.gd")
const AppSettings := preload("res://src/app/AppSettings.gd")
const VoicePacks := preload("res://src/audio/VoicePacks.gd")
const TableTheme := preload("res://src/presentation/TableTheme.gd")
const BACK_ORNAMENT := preload("res://assets/tiles/carved/back-ornament.svg")
const AiPlayer := preload("res://src/ai/AiPlayer.gd")
const SUIT_ORDERS := [
	["wan", "tiao", "tong"], ["wan", "tong", "tiao"], ["tiao", "wan", "tong"],
	["tiao", "tong", "wan"], ["tong", "wan", "tiao"], ["tong", "tiao", "wan"],
]

signal saved(changes: Dictionary)
signal cancelled
signal edit_profile_requested
signal check_update_requested
signal table_requested
signal ui_scale_changed(level: int)
signal tile_skin_changed(id: String)
signal tile_back_changed(id: String, style: String)
signal performance_changed(fps_cap: int, smart_fps: bool, clear_priority: bool)
signal accessibility_changed(haptics: bool, reduce_motion: bool)

var _fields := {}
var _error: Label
var content: VBoxContainer
var _difficulty_hint: Label
var _room_difficulty := ""
var _room_seat_difficulties := [[], [], [], []]
var _seat_diff_pools := [[], [], [], []]
var _seat_diff_buttons := []
var _seat_diff_summaries := []
var _seat_diff_reset_btn: Button
var _can_edit_difficulty := true
var tabs: TabContainer
var _operation_notice: Control
var _previous_tab := 0
var _profile_button: Button
var record_controls: Control
var _scale_buttons: Array[Button] = []
var _ui_scale := 0
var _requested_fps_cap := 60
var _care_restore := {}


func build(profile: Dictionary, can_edit_profile: bool, care_before: Dictionary = {}) -> void:
	_care_restore = care_before.duplicate()
	add_theme_constant_override("separation", 8)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	add_child(header)
	var title_col := VBoxContainer.new()
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_col.add_theme_constant_override("separation", 2)
	header.add_child(title_col)
	title_col.add_child(UI.label("设置", 28, UI.GOLD_BRIGHT))
	var boot := (Engine.get_main_loop() as SceneTree).root.get_node_or_null("PatchBoot")
	var version := str(boot.effective_version) if boot != null else str(ProjectSettings.get_setting("application/config/version", "2.4.4"))
	title_col.add_child(UI.label("牌桌外观、理牌偏好与语音音效 · v" + version, 14, UI.MUTED))
	var update_button := UI.button("检查更新", func(): check_update_requested.emit())
	update_button.custom_minimum_size = Vector2(116, 42)
	header.add_child(update_button)
	var profile_button := UI.button("个人资料", func(): edit_profile_requested.emit())
	_profile_button = profile_button
	profile_button.custom_minimum_size = Vector2(124, 42)
	header.add_child(profile_button)
	profile_button.visible = can_edit_profile

	tabs = TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(tabs)

	# 页签 1：对局（双栏分区：左侧牌桌外观与提示 + 右侧理牌与对局规则，零滚动完整展示）
	content = _page("对局", "match")
	var match_cols := HBoxContainer.new()
	match_cols.add_theme_constant_override("separation", 14)
	match_cols.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(match_cols)

	var look_fields := _section_card(match_cols, "牌桌外观与辅助")
	var theme_opt := _option_with_swatch(look_fields, "牌桌主题", "table_theme", TableTheme.table_labels(), TableTheme.TABLE_OPTION_ORDER, profile.get("table_theme", TableTheme.RANDOM_TABLE), true)
	var back_style := _option(look_fields, "牌背样式", "tile_back_style", TableTheme.TILE_BACK_STYLES.values(),
		TableTheme.TILE_BACK_STYLES.keys(), profile.get("tile_back_style", "legacy"))
	_option_with_swatch(look_fields, "牌背颜色", "tile_back", TableTheme.tile_back_labels(), TableTheme.TILE_BACK_ORDER,
		profile.get("tile_back", "jade"), false, back_style)
	_toggle(look_fields, "听牌与同牌提示", "smart_hints", profile.get("smart_hints", true))
	_toggle(look_fields, "AI出牌参谋", "teaching_enabled", profile.get("teaching_enabled", false))

	var play_fields := _section_card(match_cols, "理牌与对局习惯")
	_option(play_fields, "拿牌动作", "draw_style", ["A", "B", "随机"], ["a", "b", "random"], profile.draw_style)
	_option(play_fields, "花色顺序", "suit_order", ["万 · 条 · 筒", "万 · 筒 · 条", "条 · 万 · 筒", "条 · 筒 · 万", "筒 · 万 · 条", "筒 · 条 · 万"], SUIT_ORDERS, profile.suit_order)
	_option(play_fields, "理牌优先", "hand_priority", ["多张优先", "大牌优先"], ["multiple", "pattern"], profile.hand_priority)
	_toggle(play_fields, "新手排法", "novice", profile.novice)
	_option(play_fields, "人机风格", "difficulty", AiPlayer.option_labels(), AiPlayer.OPTION_ORDER, profile.difficulty)
	_difficulty_hint = UI.label("人机风格：新建牌局时生效", 12, UI.MUTED)
	play_fields.get_parent().add_child(_difficulty_hint)

	_build_seat_difficulties_section(content, profile.get("seat_difficulties", [[], [], [], []]))

	# 页签 2：声音（仅包含音频与语音控制，双栏分组清爽排布）
	var sound_page := _page("声音", "sound")
	var sound_cols := HBoxContainer.new()
	sound_cols.add_theme_constant_override("separation", 14)
	sound_cols.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sound_page.add_child(sound_cols)

	var bgm_fields := _section_card(sound_cols, "音乐与牌桌音效")
	_toggle(bgm_fields, "背景音乐", "music", profile.music)
	_slider(bgm_fields, "音乐音量", "music_volume", profile.music_volume)
	_toggle(bgm_fields, "牌桌音效", "effects_enabled", profile.effects_enabled)
	_slider(bgm_fields, "音效音量", "effects_volume", profile.effects_volume)
	var credit_lbl := UI.label("配乐：《Ripples》 · Kevin MacLeod · CC BY 4.0", 12, UI.MUTED)
	credit_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bgm_fields.get_parent().add_child(credit_lbl)

	var voice_fields := _section_card(sound_cols, "报牌语音与联机通话")
	_toggle(voice_fields, "报牌声音", "voice_enabled", profile.voice_enabled)
	_option(voice_fields, "报牌音色", "voice_pack", VoicePacks.ORDER.map(func(id): return VoicePacks.LABELS[id]), VoicePacks.ORDER, profile.voice_pack)
	_slider(voice_fields, "报牌音量", "voice_volume", profile.voice_volume)
	_slider(voice_fields, "麦克风音量", "microphone_gain", profile.microphone_gain)
	_slider(voice_fields, "听筒音量", "speaker_gain", profile.speaker_gain)

	# 页签 3：显示与关怀（界面缩放、帧率与无障碍关怀）
	var display_page := _page("显示与关怀", "display_care")
	_build_scale_row(display_page, profile.get("ui_scale", 0))
	var display_cols := HBoxContainer.new()
	display_cols.add_theme_constant_override("separation", 14)
	display_cols.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	display_page.add_child(display_cols)

	var display_fields := _section_card(display_cols, "画面与性能")
	var skin := _option(display_fields, "牌面样式", "tile_skin", ["经典", "清晰牌面", "色弱友好"],
		["classic", "clear", "colorblind"], profile.get("tile_skin", "classic"))
	skin.item_selected.connect(func(index: int): tile_skin_changed.emit(str(skin.get_item_metadata(index))))
	var qualities := UI.MotionFX.MotionConfig.QUALITY_LABELS
	_option(display_fields, "画质", "quality", qualities.values(), qualities.keys(), profile.get("quality", UI.MotionFX.MotionConfig.DEFAULT_QUALITY))
	var fps_option := _option(display_fields, "帧率上限", "fps_cap", [], [], profile.fps_cap)
	_fill_fps_options(profile.fps_cap)
	_toggle(display_fields, "智能降帧", "smart_fps", profile.smart_fps)
	_toggle(display_fields, "清晰优先", "clear_priority", profile.clear_priority)
	fps_option.item_selected.connect(func(index: int):
		_requested_fps_cap = int(fps_option.get_item_metadata(index))
		_preview_performance())
	for id in ["smart_fps", "clear_priority"]:
		_fields[id].toggled.connect(func(_pressed: bool): _preview_performance())

	var care_fields := _section_card(display_cols, "关怀与操作反馈")
	_toggle(care_fields, "关怀模式", "care_mode", profile.care_mode)
	_toggle(care_fields, "触觉反馈", "haptics", profile.haptics)
	_toggle(care_fields, "减少动效", "reduce_motion", profile.reduce_motion)
	_fields.care_mode.toggled.connect(_toggle_care)
	for key in ["haptics", "reduce_motion"]:
		_fields[key].toggled.connect(func(_pressed: bool): _preview_accessibility())

	_error = UI.label("", 15, Color("#ffb2a4"))
	_error.set_meta("page_label", "设置保存提示")
	_error.hide()
	add_child(_error)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 10)
	add_child(buttons)
	var notice := HBoxContainer.new()
	notice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(notice)
	var notice_label := UI.label("轮到你操作", 16, UI.GOLD_BRIGHT)
	notice_label.clip_text = true
	notice_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	notice.add_child(notice_label)
	var return_btn := UI.button("返回牌桌", func(): table_requested.emit(), true)
	return_btn.custom_minimum_size = Vector2(110, 44)
	notice.add_child(return_btn)
	_operation_notice = notice
	notice.hide()
	var cancel_btn := UI.button("取消", func(): cancelled.emit())
	cancel_btn.custom_minimum_size = Vector2(108, 44)
	buttons.add_child(cancel_btn)
	var save_btn := UI.button("保存", func(): saved.emit(values()), true)
	save_btn.custom_minimum_size = Vector2(128, 44)
	buttons.add_child(save_btn)
	tabs.tab_changed.connect(_tab_changed)
	UI.focus_later(profile_button if can_edit_profile else theme_opt)


func reset_values(profile: Dictionary, can_edit_profile: bool, care_before: Dictionary = {}) -> void:
	_care_restore = care_before.duplicate()
	_ui_scale = int(profile.get("ui_scale", 0))
	_scale_buttons[_ui_scale].set_pressed_no_signal(true)
	_fill_fps_options(profile.fps_cap)
	for key in _fields:
		if key == "fps_cap" or not profile.has(key): continue
		var field: Control = _fields[key]
		if field is OptionButton:
			for index in field.item_count:
				if field.get_item_metadata(index) == profile[key]:
					field.select(index)
					field.item_selected.emit(index)
					break
		elif field is CheckButton:
			_set_toggle_value(field, profile[key])
		elif field is HSlider:
			field.value = profile[key]
	_profile_button.visible = can_edit_profile
	_apply_seat_difficulties_ui(profile.get("seat_difficulties", [[], [], [], []]))
	show_error("")
	tabs.current_tab = 0
	UI.focus_later(_profile_button if can_edit_profile else _fields.table_theme)


func dismiss_option_popup() -> bool:
	for field in _fields.values():
		if field is OptionButton and field.is_visible_in_tree() and field.get_popup().visible:
			field.get_popup().hide()
			return true
	return false


func _tab_changed(index: int) -> void:
	var page := tabs.get_tab_control(index)
	var config := UI.MotionFX.MotionConfig.section("overlay")
	var detail := UI.MotionFX.MotionConfig.is_detail()
	var direction := signi(index - _previous_tab)
	UI.MotionFX.stop(tabs.get_tab_control(_previous_tab))
	UI.MotionFX._slide(page, true, Vector2.RIGHT * direction * float(config.popup_offset_y) if detail else Vector2.ZERO,
		config.toast_in if detail else config.badge_in, UI.MotionFX.MotionConfig.value("panel", "ease_trans"))
	_previous_tab = index


func _page(title: String, id: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.set_meta("page_id", id)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.scroll_deadzone = 12
	tabs.add_child(scroll)
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_PASS
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 4)
	margin.add_theme_constant_override("margin_right", 4)
	margin.add_theme_constant_override("margin_top", 4)
	margin.add_theme_constant_override("margin_bottom", 8)
	scroll.add_child(margin)
	var page := VBoxContainer.new()
	page.mouse_filter = Control.MOUSE_FILTER_PASS
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 8 if id == "display" else 12)
	margin.add_child(page)
	return page


func _build_scale_row(parent: VBoxContainer, level: int) -> void:
	_ui_scale = level
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	parent.add_child(row)
	row.add_child(UI.label("界面大小", 19, UI.GOLD))
	var group := ButtonGroup.new()
	for index in UI.UI_SCALES.size():
		var button := UI.button(["标准", "大", "特大"][index], _select_ui_scale.bind(index))
		button.toggle_mode = true
		button.button_group = group
		button.custom_minimum_size.y = 40
		button.add_theme_font_size_override("font_size", 19)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.set_pressed_no_signal(index == level)
		row.add_child(button)
		_scale_buttons.append(button)


func _select_ui_scale(level: int) -> void:
	if level == _ui_scale: return
	_ui_scale = level
	ui_scale_changed.emit(level)

func _fill_fps_options(configured: int) -> void:
	_requested_fps_cap = configured
	var option: OptionButton = _fields.fps_cap
	option.clear()
	var caps := UI.MotionFX.MotionConfig.available_fps_caps(DisplayServer.screen_get_refresh_rate(), configured)
	for cap in caps:
		option.add_item("%d FPS" % cap)
		option.set_item_metadata(option.item_count - 1, cap)
	option.select(caps.find(mini(configured, caps.back())))

func _preview_performance() -> void:
	performance_changed.emit(_requested_fps_cap, _fields.smart_fps.button_pressed, _fields.clear_priority.button_pressed)


func _preview_accessibility() -> void:
	accessibility_changed.emit(_fields.haptics.button_pressed, _fields.reduce_motion.button_pressed)


func care_restore() -> Dictionary:
	return _care_restore.duplicate()


func _toggle_care(enabled: bool) -> void:
	var preferences := _care_restore
	if enabled:
		_care_restore = AppSettings.care_snapshot(values(), AppSettings.DEFAULTS)
		preferences = AppSettings.CARE_PRESET
	elif preferences.is_empty():
		preferences = AppSettings.care_snapshot({}, AppSettings.DEFAULTS)
	if not enabled:
		_care_restore = {}
	_scale_buttons[preferences.ui_scale].set_pressed_no_signal(true)
	_select_ui_scale(preferences.ui_scale)
	var skin: OptionButton = _fields.tile_skin
	for index in skin.item_count:
		if skin.get_item_metadata(index) == preferences.tile_skin:
			skin.select(index)
			break
	for key in ["clear_priority", "haptics", "reduce_motion"]:
		_set_toggle_value(_fields[key], preferences[key])
	tile_skin_changed.emit(preferences.tile_skin)
	_preview_performance()
	_preview_accessibility()


static func _set_toggle_value(field: CheckButton, value: bool) -> void:
	field.set_pressed_no_signal(value)
	field.text = "已开启" if value else "已关闭"


func _section_card(parent: Control, heading: String) -> GridContainer:
	var card := PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UI.card(Color("#0c201be6"), 12, 8, Color("#3e6253"), 1))
	parent.add_child(card)
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_PASS
	col.add_theme_constant_override("separation", 5)
	card.add_child(col)
	col.add_child(UI.label(heading, 15, UI.GOLD))
	var fields := GridContainer.new()
	fields.columns = 2
	fields.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fields.add_theme_constant_override("h_separation", 12)
	fields.add_theme_constant_override("v_separation", 5)
	col.add_child(fields)
	return fields


func show_operation_reminder(active: bool) -> void:
	_operation_notice.visible = active


func show_error(text: String) -> void:
	_error.text = text
	_error.visible = not text.is_empty()


func apply_room(room: Dictionary, can_edit: bool) -> void:
	var chosen: String = room.get("next_difficulty", room.get("difficulty", "medium"))
	var room_pools := AiPlayer.normalize_seat_difficulties(room.get("next_seat_difficulties", room.get("seat_difficulties", [[], [], [], []])))
	var cur_pools := AiPlayer.normalize_seat_difficulties(room.get("seat_difficulties", [[], [], [], []]))
	var option: OptionButton = _fields.difficulty
	if chosen != _room_difficulty or can_edit != _can_edit_difficulty:
		for index in option.item_count:
			if option.get_item_metadata(index) == chosen:
				option.select(index)
	if room_pools != _room_seat_difficulties or can_edit != _can_edit_difficulty:
		_apply_seat_difficulties_ui(room_pools)
	_room_difficulty = chosen
	_room_seat_difficulties = room_pools.duplicate(true)
	_can_edit_difficulty = can_edit
	option.disabled = not can_edit
	_set_seat_difficulties_editable(can_edit)
	var pending: bool = room.get("difficulty", chosen) != chosen or cur_pools != room_pools
	_difficulty_hint.text = ("下一局生效" if pending else "局中修改从下一局生效") if can_edit else ("房主设置 · 下一局生效" if pending else "房主设置")


func _build_seat_difficulties_section(parent: Control, initial_pools) -> void:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UI.card(Color("#0c201be6"), 12, 10, Color("#3e6253"), 1))
	parent.add_child(card)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	card.add_child(col)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	col.add_child(top)
	var heading := UI.label("分座位人机难度（可多选，多选每局随机；不选则跟随上方人机风格）", 14, UI.GOLD)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(heading)
	_seat_diff_reset_btn = UI.button("全部跟随默认", func():
		_apply_seat_difficulties_ui([[], [], [], []])
	)
	_seat_diff_reset_btn.custom_minimum_size = Vector2(124, 38)
	_seat_diff_reset_btn.add_theme_font_size_override("font_size", 14)
	top.add_child(_seat_diff_reset_btn)

	_seat_diff_buttons.clear()
	_seat_diff_summaries.clear()
	var winds := ["东家", "南家", "西家", "北家"]
	var normal_box := UI.card(Color("#122922"), 8, 4, Color("#3c5e4f"), 1)
	var hover_box := UI.card(Color("#1a382e"), 8, 4, Color("#6e9e84"), 1)
	var pressed_box := UI.card(Color("#26523f"), 8, 4, UI.GOLD_BORDER, 2)
	var disabled_box := UI.card(Color("#101f1ae0"), 8, 4, Color("#2b4238"), 1)

	for seat in 4:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		col.add_child(row)
		var seat_lbl := UI.label(winds[seat], 14, UI.INK)
		seat_lbl.custom_minimum_size.x = 40
		row.add_child(seat_lbl)

		var pills := HBoxContainer.new()
		pills.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pills.add_theme_constant_override("separation", 5)
		row.add_child(pills)
		var seat_btns := []
		for key in AiPlayer.STYLE_KEYS:
			var btn := Button.new()
			btn.toggle_mode = true
			btn.text = AiPlayer.display_name(key)
			btn.custom_minimum_size = Vector2(0, 40)
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			btn.add_theme_font_size_override("font_size", 14)
			btn.add_theme_stylebox_override("normal", normal_box)
			btn.add_theme_stylebox_override("hover", hover_box)
			btn.add_theme_stylebox_override("pressed", pressed_box)
			btn.add_theme_stylebox_override("hover_pressed", pressed_box)
			btn.add_theme_stylebox_override("disabled", disabled_box)
			btn.add_theme_color_override("font_pressed_color", UI.GOLD_BRIGHT)
			btn.set_meta("style_key", key)
			btn.toggled.connect(func(_pressed: bool): _on_seat_pill_toggled(seat))
			pills.add_child(btn)
			seat_btns.append(btn)
		_seat_diff_buttons.append(seat_btns)

		var summary := UI.label("跟随默认", 13, UI.MUTED)
		summary.custom_minimum_size.x = 116
		summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(summary)
		_seat_diff_summaries.append(summary)

	_apply_seat_difficulties_ui(initial_pools)


func _on_seat_pill_toggled(seat: int) -> void:
	if seat < 0 or seat >= _seat_diff_buttons.size():
		return
	var selected := []
	for btn in _seat_diff_buttons[seat]:
		if btn.button_pressed:
			selected.append(str(btn.get_meta("style_key")))
	_seat_diff_pools[seat] = AiPlayer.normalize_seat_difficulties([selected, [], [], []])[0]
	_refresh_seat_diff_summary(seat)


func _apply_seat_difficulties_ui(raw_pools) -> void:
	_seat_diff_pools = AiPlayer.normalize_seat_difficulties(raw_pools)
	for seat in mini(4, _seat_diff_buttons.size()):
		var pool: Array = _seat_diff_pools[seat]
		for btn in _seat_diff_buttons[seat]:
			var key := str(btn.get_meta("style_key"))
			btn.set_pressed_no_signal(key in pool)
		_refresh_seat_diff_summary(seat)


func _refresh_seat_diff_summary(seat: int) -> void:
	if seat < 0 or seat >= _seat_diff_summaries.size():
		return
	var pool: Array = _seat_diff_pools[seat]
	var lbl: Label = _seat_diff_summaries[seat]
	if pool.is_empty():
		lbl.text = "跟随默认"
		lbl.add_theme_color_override("font_color", UI.MUTED)
	elif pool.size() == 1:
		lbl.text = "固定 · " + AiPlayer.display_name(str(pool[0]))
		lbl.add_theme_color_override("font_color", UI.INK)
	else:
		lbl.text = AiPlayer.pool_label(pool)
		lbl.add_theme_color_override("font_color", UI.GOLD_BRIGHT)
	if is_instance_valid(_seat_diff_reset_btn):
		var any_custom := false
		for p in _seat_diff_pools:
			if not p.is_empty():
				any_custom = true
				break
		_seat_diff_reset_btn.disabled = (not _can_edit_difficulty) or (not any_custom)


func _set_seat_difficulties_editable(can_edit: bool) -> void:
	for seat_btns in _seat_diff_buttons:
		for btn in seat_btns:
			btn.disabled = not can_edit
	_refresh_seat_diff_summary(0)


func _add_field(fields: GridContainer, text: String, key: String, control: Control) -> void:
	var lbl := UI.label(text, 15, UI.INK)
	lbl.custom_minimum_size.x = 108
	fields.add_child(lbl)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	control.custom_minimum_size.y = 38
	fields.add_child(control)
	_fields[key] = control


func _toggle(fields: GridContainer, text: String, key: String, value: bool, credit: String = "") -> void:
	var toggle := CheckButton.new()
	toggle.text = "已开启" if value else "已关闭"
	toggle.button_pressed = value
	toggle.toggled.connect(func(pressed: bool): toggle.text = "已开启" if pressed else "已关闭")
	if credit.is_empty():
		_add_field(fields, text, key, toggle)
		return
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.add_child(toggle)
	var credit_lbl := UI.label(credit, 12, UI.MUTED)
	credit_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	credit_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(credit_lbl)
	_add_field(fields, text, key, row)
	_fields[key] = toggle


func _slider(fields: GridContainer, text: String, key: String, value: float) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.01
	slider.value = value
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.custom_minimum_size.y = 32
	row.add_child(slider)
	var amount := UI.label("%d%%" % roundi(value * 100.0), 14, UI.GOLD)
	amount.custom_minimum_size.x = 44
	amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(amount)
	slider.value_changed.connect(func(level): amount.text = "%d%%" % roundi(level * 100.0))
	_add_field(fields, text, key, row)
	_fields[key] = slider


func _option(fields: GridContainer, text: String, key: String, labels: Array, option_values: Array, chosen) -> OptionButton:
	var option := OptionButton.new()
	for index in labels.size():
		option.add_item(labels[index])
		option.set_item_metadata(index, option_values[index])
		if chosen == option_values[index]:
			option.select(index)
	_add_field(fields, text, key, option)
	return option


func _option_with_swatch(fields: GridContainer, text: String, key: String, labels: Array, option_values: Array, chosen, is_table: bool,
		back_style: OptionButton = null) -> OptionButton:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var option := OptionButton.new()
	option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for index in labels.size():
		option.add_item(labels[index])
		option.set_item_metadata(index, option_values[index])
		if chosen == option_values[index]:
			option.select(index)
	row.add_child(option)

	var preview := PanelContainer.new()
	preview.custom_minimum_size = Vector2(72, 38)
	preview.add_theme_stylebox_override("panel", UI.card(Color("#091713"), 8, 4, Color("#4a6e5e"), 1))
	row.add_child(preview)
	var chips := HBoxContainer.new()
	chips.alignment = BoxContainer.ALIGNMENT_CENTER
	chips.add_theme_constant_override("separation", 4)
	preview.add_child(chips)
	var chip_nodes: Array[ColorRect] = []
	for _i in (3 if is_table else 2):
		var c := ColorRect.new()
		c.custom_minimum_size = Vector2(16 if is_table else 24, 22)
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chips.add_child(c)
		chip_nodes.append(c)
	var ornament: TextureRect
	if back_style != null:
		ornament = TextureRect.new()
		ornament.texture = BACK_ORNAMENT
		ornament.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ornament.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ornament.modulate = Color(1.0, 1.0, 1.0, 0.70)
		ornament.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip_nodes[0].add_child(ornament)
		ornament.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var refresh_swatch := func(idx: int) -> void:
		var id := str(option.get_item_metadata(maxi(0, idx)))
		if is_table:
			var data := TableTheme.table_data(id)
			chip_nodes[0].color = data.felt_center
			chip_nodes[1].color = TableTheme.table_data("indigo_ginkgo").felt_center if id == TableTheme.RANDOM_TABLE else data.wood
			chip_nodes[2].color = TableTheme.table_data("plum_lacquer").felt_center if id == TableTheme.RANDOM_TABLE else data.trim_gold
		else:
			var data := TableTheme.tile_back_data(id)
			var style := str(back_style.get_selected_metadata())
			chip_nodes[0].color = TableTheme.tile_back_color(id, style)
			chip_nodes[1].color = data.ivory
			ornament.visible = style == "carved"
			tile_back_changed.emit(id, style)
	refresh_swatch.call(option.selected)
	option.item_selected.connect(refresh_swatch)
	if back_style != null:
		back_style.item_selected.connect(func(_idx: int): refresh_swatch.call(option.selected))

	_add_field(fields, text, key, row)
	_fields[key] = option
	return option


func values() -> Dictionary:
	var changes := {"ui_scale": _ui_scale, "fps_cap": _requested_fps_cap}
	for key in _fields:
		if key == "fps_cap": continue
		var field: Control = _fields[key]
		if field is OptionButton:
			changes[key] = field.get_item_metadata(field.selected)
		elif field is CheckButton:
			changes[key] = field.button_pressed
		elif field is HSlider:
			changes[key] = field.value
	changes["seat_difficulties"] = AiPlayer.normalize_seat_difficulties(_seat_diff_pools)
	return changes
