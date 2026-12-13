extends Control

const OnlineSessionFlow := preload("res://src/app/OnlineSessionFlow.gd")
const TableSettlementFlow := preload("res://src/app/TableSettlementFlow.gd")
const MainLobbyBuilder := preload("res://src/app/MainLobbyBuilder.gd")
const StartupLoading := preload("res://src/app/StartupLoading.gd")
const LeaveConfirmOverlay := preload("res://src/app/LeaveConfirmOverlay.gd")
const UpdateManager := preload("res://src/app/UpdateManager.gd")
const UpdateDialog := preload("res://src/app/UpdateDialog.gd")
const UI := preload("res://src/app/AppTheme.gd")
const AppBackdrop := preload("res://src/app/AppBackdrop.gd")
const CharacterArt := preload("res://src/app/CharacterArt.gd")
const ReconnectOverlay := preload("res://src/app/ReconnectOverlay.gd")
const Preferences := preload("res://src/app/AppSettings.gd")
const SettingsPanel := preload("res://src/app/SettingsPanel.gd")
const ProfileSetup := preload("res://src/app/ProfileSetup.gd")
const PlayerBadge := preload("res://src/app/PlayerBadge.gd")
const TableActionButton := preload("res://src/app/TableActionButton.gd")
const WinFeedback := preload("res://src/app/WinFeedback.gd")
const FlipChickenReveal := preload("res://src/app/FlipChickenReveal.gd")
const ActionEffectsStage := preload("res://src/app/ActionEffectsStage.gd")
const TingAssistantOverlay := preload("res://src/app/TingAssistantOverlay.gd")
const StatusTelemetryBar := preload("res://src/app/StatusTelemetryBar.gd")
const PlayerProgress := preload("res://src/app/PlayerProgress.gd")
const CareerPanel := preload("res://src/app/CareerPanel.gd")
const TutorialProgress := preload("res://src/tutorial/TutorialProgress.gd")
const TutorialStages := preload("res://src/tutorial/TutorialStages.gd")
const TutorialSession := preload("res://src/tutorial/TutorialSession.gd")
const TutorialPanel := preload("res://src/app/TutorialPanel.gd")
const TutorialPlayOverlay := preload("res://src/app/TutorialPlayOverlay.gd")
const TitleTile := preload("res://src/app/TitleTile.gd")
const Seats := preload("res://src/domain/Seats.gd")
const TurnClockView := preload("res://src/app/TurnClockView.gd")
const SettlementView := preload("res://src/app/SettlementView.gd")
const SettlementNames := preload("res://src/app/SettlementNames.gd")
const HandOrder := preload("res://src/presentation/HandOrder.gd")
const HandArrangement := preload("res://src/presentation/HandArrangement.gd")
const HandSortController := preload("res://src/presentation/HandSortController.gd")
const HandSort := preload("res://src/presentation/HandSort.gd")
const HudLayout := preload("res://src/presentation/HudLayout.gd")
const MotionConfig := preload("res://src/presentation/MotionConfig.gd")
const PageLayout := preload("res://src/presentation/PageLayout.gd")
const SettlementPlacement := preload("res://src/presentation/SettlementPlacement.gd")
const Room := preload("res://src/session/RoomSession.gd")
const Dice := preload("res://src/runtime/DiceRoll.gd")
const GameClient := preload("res://src/network/GameClient.gd")
const RoomDirectory := preload("res://src/network/RoomDirectory.gd")
const RoomBrowser := preload("res://src/app/RoomBrowser.gd")
const TableTransition := preload("res://src/presentation/TableTransition.gd")
const TableView := preload("res://src/presentation/TableView.gd")
const TableTheme := preload("res://src/presentation/TableTheme.gd")
const TileArt := preload("res://src/presentation/TileArt.gd")
const VoiceController := preload("res://src/audio/VoiceController.gd")
const SoundStage := preload("res://src/audio/SoundStage.gd")
const TeachingController := preload("res://src/ai/TeachingController.gd")
const AiPlayer := preload("res://src/ai/AiPlayer.gd")
const RoundCoachTracker := preload("res://src/ai/RoundCoachTracker.gd")
const RoundReviewPanel := preload("res://src/app/RoundReviewPanel.gd")
const WINDS := ["东", "南", "西", "北"]
const MODE_NAMES := {"solo": "单机", "online": "在线"}
const RECOVERY_RETRY_SECONDS := OnlineSessionFlow.RECOVERY_RETRY_SECONDS
const ACTION_NAMES := {
	"discard": "出牌", "ready": "报听", "concealed_kong": "暗杠", "add_kong": "加杠",
	"self_win": "自摸", "win": "胡", "pong": "碰", "kong": "杠", "pass": "过",
}
const ACTION_ORDER := ["pong", "kong", "win", "concealed_kong", "add_kong", "self_win", "ready", "pass"]
const ACTION_HAPTICS_MS := {
	"discard": 20, "ready": 20, "pong": 40, "kong": 40,
	"concealed_kong": 40, "add_kong": 40, "win": 80, "self_win": 80,
}
const HIDDEN_HUD := ["teaching","notice","arrangement"]
var _client: GameClient
var _directory: RoomDirectory
var _update_manager: UpdateManager
var _update_dialog: UpdateDialog
var _lobby_update_button: Button
var _startup_update_prompted := false
var _voice: VoiceController
var _sound: SoundStage
var _teaching: TeachingController
var _teaching_enabled := false
var _coach_tracker := RoundCoachTracker.new()
var _round_review_panel: RoundReviewPanel
var _round_review_cache_key := ""
var _round_review_mistakes: Array = []
var _table: TableView
var _dice: Dice
var _settings: Preferences
var _progress: PlayerProgress
var _tutorial_progress: TutorialProgress
var _tutorial_session: TutorialSession
var _tutorial_overlay: TutorialPlayOverlay
var _tutorial_panel: TutorialPanel
var _tutorial_stage_id := ""
var _tutorial_hint_ids: Array[int] = []
var _before_tutorial := "connect"
var _lobby_tutorial_button: Button
var _before_career := "connect"
var _before_profile := "connect"
var _last_back_ms := 0
var _order := HandOrder.new()
var _arrangement := HandArrangement.new()
var _hud_controls := {}
var _page_key := ""
var _page_controls := {}
var _page_panel: PanelContainer
var _page_content: VBoxContainer
var _page_width := 680.0
var _menu_pages := {}
var _transient_frame: CenterContainer
var _lobby_identity: Button
const MENU_FIELDS := ["_page_key", "_page_controls", "_page_panel", "_page_content", "_page_width", "_status", "_profile_setup"]
const LOBBY_FIELDS := ["_online_count", "_online_results", "_online_options", "_online_name", "_online_filter", "_room_number", "_directory_url", "_discard_seconds", "_response_seconds", "_lobby_update_button", "_lobby_identity", "_lobby_tutorial_button"]
const ROOM_FIELDS := ["_room_name", "_seat_choices", "_ready_button", "_room_result_button"]
var _room_result_button: Button
var _modal_page_key:=""
var _modal_page_controls:={}
var _restore_button: Button
var _hud_layout_queued := false
var _sorter: HandSortController
var _sort_button: Button
var _sort_status: Label
var _sort_plans := []
var _sort_index := -1
var _sort_scope_cache := {}
var _sort_busy := false
var _sort_wait_ack := false
var _sort_decline_prompt := -1
var _sort_decline_ready := false
var _restore_scope := {}
var _original_fps_cap := Engine.max_fps
var _fps_cap := 60
var _smart_fps := true
var _haptics_enabled := true
var _fps_throttled := false
var _last_frame_activity := 0
var _active_touches := {}
var _mouse_dragging := false
var _screen := "home"
var table_layout_review:=OS.get_cmdline_user_args().has("--table-layout-review")
var table_play_only:bool=OS.has_feature("mobile") or OS.get_cmdline_user_args().has("--table-play")
var _mode := "solo"
var _view := {}
var _round_projection := {}
var _clock := {}
var _result_seen := ""
var _before_settings := "home"
var _settings_shade: ColorRect
var _settings_exit: Control
var _settings_draft := {}
var _settings_care_draft := {}
var _room_settings_panel: SettingsPanel
var _profile_setup: ProfileSetup
var _settlement_names: SettlementNames
var _next_round_button: Button
var _peek_return_button: Button
var _settlement_peeking := false
var _settlement_area := Rect2()
var _leave_overlay: Control
var _leave_focus: Control
var _board_mouse_filter := Control.MOUSE_FILTER_STOP
var _keyboard_height := 0
var _poll_keyboard := false
var _restoring := false
enum TableRecovery { NONE, RETRYING, CLOSED }
var _table_recovery := TableRecovery.NONE
var _live_ticket := {}
var _recovery_ticket := {}
var _recovery_retries := 0
var _recovery_timer := Timer.new()
var _application_paused := false
var _foreground_shade: ReconnectOverlay
var _leaving := false
var _status_text := ""
var _tile_action := ""
var _action_key := {}
var _insert_plan := {}
var _layout_warning := ""
var _restore_display_next := false
var _published_display := []
var _drag_position := []
var _published_motion_at := -50
var _last_drag_sound_ms := 0
var _last_drag_sound_slot := -1
var _shown_cues := {}
var _completed_presentation := {}
var _backdrop: Control
var _board: SubViewportContainer
var _board_world: SubViewport
var _safe: Control
var _frame: CenterContainer
var _hud: Control
var _status: Label
var _table_message: Label
var _timer: Label
var _clock_face: TurnClockView
var _wall_pill: PanelContainer
var _wall_count_label: Label
var _navigation: HBoxContainer
var _teaching_button: Button
var _auto_play_button: Button
var _auto_play_style_active := false
var _teaching_status: Label
var _teaching_advice: PanelContainer
var _teaching_tile_card: PanelContainer
var _teaching_tile_face: TextureRect
var _teaching_waits_row: HBoxContainer
var _teaching_risk_label: Label
var _recommended_action := ""
var _recommended_tile := -1
var _voice_status_text := ""
var _last_voice_toast := ""
var _speaker_error := ""
var _buttons: Control
var _response_preview: PanelContainer
var _response_tile_face: TextureRect
var _table_theme_rng := RandomNumberGenerator.new()
var _random_table_theme := ""
var _table_theme_round := []
var _win_feedback: WinFeedback
var _flip_reveal: FlipChickenReveal
var _pending_settlement_key := ""
var _fx_stage: ActionEffectsStage
var _ting_overlay: TingAssistantOverlay
var _telemetry_bar: StatusTelemetryBar
var _chicken_reveal_tween: Tween
var _identities: Array[PlayerBadge] = []
var _seat_choices: Array[Button] = []
var _room_name: Label
var _ready_button: Button
var _record_button: Button
var _record_status: Label
var _room_number: LineEdit
var _discard_seconds: SpinBox
var _response_seconds: SpinBox
var _room_inspector: GameClient
var _transition: TableTransition
var _board_fade_from := 0.0
var _hud_fade: Tween
var _directory_url: LineEdit
var _online_name: LineEdit
var _online_filter: LineEdit
var _online_results: RoomBrowser
var _online_options: MainLobbyBuilder.Drawer
var _online_count: Label
var _join_dialog: MainLobbyBuilder.JoinDialog
var _closing_leave: Control
var _lobby_backdrop: Control
var _entry_origin := {}
var _online_rooms: Array = []
var _startup_loading := false
var _startup_page: StartupLoading
var _ui_scale_level := 0


func _ready() -> void:
	get_tree().auto_accept_quit = false
	theme = UI.build()
	_startup_loading = DisplayServer.get_name() != "headless" and not OS.get_cmdline_user_args().has("--skip-startup-loading")
	if _startup_loading:
		_screen = "loading"
		_startup_page = StartupLoading.new()
		add_child(_startup_page)
		await get_tree().process_frame
		if not await _startup_page.load_resources(): return
	if _settings == null:
		_settings = Preferences.new()
	if _progress == null:
		_progress = PlayerProgress.new(_settings._path.get_base_dir().path_join("dongxiu-career-v1.cfg"))
	if _tutorial_progress == null:
		_tutorial_progress = TutorialProgress.new(_settings._path.get_base_dir().path_join("dongxiu-tutorial-v1.cfg"))
	_transition = TableTransition.new()
	add_child(_transition)
	_transition.finished.connect(_transition_finished)
	_transition.crossfade_progress.connect(_fade_board)
	_order.set_suit_order(_settings.profile().suit_order)
	_teaching_enabled = _settings.profile().get("teaching_enabled", false)
	_setup_services()
	_setup_sound()
	_apply_quality(_settings.profile().quality)
	_apply_display_preferences(_settings.profile())
	get_viewport().gui_focus_changed.connect(_keyboard_focus_changed)
	_apply_table_theme(_settings.profile())
	_backdrop = AppBackdrop.new()
	add_child(_backdrop)
	move_child(_backdrop, 0)
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_safe = Control.new()
	_safe.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_safe)
	_safe.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_frame = CenterContainer.new()
	_transient_frame = _frame
	_frame.mouse_filter = MOUSE_FILTER_IGNORE
	_safe.add_child(_frame)
	_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_hud()
	_sorter = HandSortController.new(); add_child(_sorter)
	_sorter.completed.connect(_sort_completed)
	_settlement_names = SettlementNames.new()
	_safe.add_child(_settlement_names)
	for badge in _settlement_names.badges:badge.resized.connect(_queue_hud_layout)
	_settlement_names.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_settlement_names.anchor_left = 0.59
	_settlement_names.hide()
	_win_feedback = WinFeedback.new()
	_safe.add_child(_win_feedback)
	_win_feedback.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	TableSettlementFlow.setup_flip_reveal(self)
	_fx_stage = ActionEffectsStage.new()
	_safe.add_child(_fx_stage)
	_fx_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ting_overlay = TingAssistantOverlay.new()
	_safe.add_child(_ting_overlay)
	_ting_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tutorial_overlay = TutorialPlayOverlay.new()
	_safe.add_child(_tutorial_overlay)
	_ting_overlay.place_toasts_below(_tutorial_overlay.guide_bar())
	_tutorial_overlay.replay_requested.connect(_replay_tutorial_stage)
	_tutorial_overlay.next_stage_requested.connect(_start_tutorial_stage)
	_tutorial_overlay.exit_to_map_requested.connect(_exit_tutorial_to_map)
	_telemetry_bar = StatusTelemetryBar.new()
	_safe.add_child(_telemetry_bar)
	_foreground_shade = ReconnectOverlay.new()
	add_child(_foreground_shade)
	_foreground_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_foreground_shade.retry_requested.connect(_retry_table)
	_foreground_shade.return_requested.connect(_back_home.bind("connect"))
	_update_dialog = UpdateDialog.new()
	add_child(_update_dialog)
	_update_dialog.closed.connect(_close_update_dialog)
	_update_dialog.check_requested.connect(_update_manager.check_updates)
	_update_dialog.download_requested.connect(_update_manager.start_download)
	_update_dialog.cancel_download_requested.connect(_update_manager.cancel_download)
	_update_dialog.apply_requested.connect(_update_manager.apply_and_restart)
	_update_dialog.rollback_requested.connect(_update_manager.rollback_and_restart)
	_apply_ui_scale(int(_settings.profile().ui_scale))
	resized.connect(_fit_safe_area)
	_safe.resized.connect(_fit_profile_setup)
	_safe.item_rect_changed.connect(_fit_modal_shades)
	_fit_safe_area()
	if _startup_loading:
		move_child(_startup_page, get_child_count() - 1)
		await _warm_startup_table()
		_startup_loading = false
		_startup_page.queue_free()
	_confirm_patch_boot.call_deferred()
	if _settings.profile_complete():
		_enter_home()
	else:
		_show("profile_setup")

func _warm_startup_table() -> void:
	_startup_page.update_stage(60.0, "正在准备麻将牌…")
	_table.prewarm_visuals()
	for batch in 9:
		_table.prewarm_tiles(12)
		_startup_page.update_stage(60.0 + float(batch + 1), "正在准备麻将牌…")
		await get_tree().process_frame
	_sound.prewarm_effects()
	for index in range(1, 16):
		CharacterArt.avatar(index)
		_startup_page.update_stage(70.0 + index, "正在准备玩家资料…")
		await get_tree().process_frame
	_board.show()
	_board.modulate.a = 1.0
	_board_world.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_table.show_startup_samples()
	_dice.show()
	_startup_page.update_stage(94.0, "正在准备画面…")
	for frame in 3: await RenderingServer.frame_post_draw
	_table.apply_view({})
	_dice.hide()
	_board.hide()
	_board_world.render_target_update_mode = SubViewport.UPDATE_DISABLED
	for screen in ["room", "settings", "career", "profile_edit" if _settings.profile_complete() else "profile_setup", "connect"]:
		_startup_page.update_stage(96.0, "正在准备操作界面…")
		_show(screen)
		await RenderingServer.frame_post_draw
	_startup_page.update_stage(100.0, "准备完成")
	await RenderingServer.frame_post_draw


func _setup_services() -> void:
	_update_manager = UpdateManager.new()
	add_child(_update_manager)
	_update_manager.configure(str(_settings.profile().get("update_manifest_url", "")))
	_update_manager.can_restart_callback = func(): return _view.is_empty() and _screen in ["home", "connect", "settings"]
	_update_manager.state_changed.connect(_update_state_changed)
	_update_manager.check_finished.connect(_update_check_finished)
	_setup_client()
	_directory = RoomDirectory.new()
	add_child(_directory)
	_directory.rooms_received.connect(_refresh_online)
	_directory.room_received.connect(_join_online)
	_directory.failed.connect(_directory_failed)
	_directory.room_verified.connect(_recover_online_endpoint)
	_directory.verification_failed.connect(_recovery_failed)
	_recovery_timer.one_shot = true
	_recovery_timer.timeout.connect(_recovery_timeout)
	add_child(_recovery_timer)
	_setup_teaching()
	_setup_table()

func _setup_client()->void:
	_client = GameClient.new()
	add_child(_client)
	_client.view_changed.connect(_view_changed)
	_client.status_changed.connect(_set_status)
	_client.dice_updated.connect(_dice_changed)
	_client.presentation_required.connect(_presentation_required)
	_client.session_ended.connect(_session_ended)
	_client.ticket_changed.connect(_remember_ticket)
	_client.record_submission_status.connect(_record_changed)

func _setup_teaching()->void:
	_teaching = TeachingController.new()
	add_child(_teaching)
	_teaching.recommendation_changed.connect(_receive_teaching)

func _setup_table() -> void:
	_board = SubViewportContainer.new()
	_board.stretch = true
	add_child(_board)
	_board.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_board_world = SubViewport.new()
	_board_world.own_world_3d = true
	_board_world.transparent_bg = true
	_board_world.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_board.add_child(_board_world)
	_board_world.size_changed.connect(func():
		if _screen == "settlement":
			_fit_settlement.call_deferred()
			_queue_hud_layout())
	_table = TableView.new()
	_table.animate_settlement_reveal = not table_play_only
	_board_world.add_child(_table)
	_table.tile_clicked.connect(_tile_clicked)
	_table.blocked_discard_tapped.connect(_blocked_discard_clicked)
	_table.blank_tapped.connect(_cancel_table_selection)
	_table.wall_center_requested.connect(_center_wall)
	_table.presentation_finished.connect(_presentation_finished)
	_table.hand_stability_changed.connect(_update_hand_actions)
	_table.layout_conflict.connect(_layout_conflict)
	_table.drag_started.connect(_drag_started)
	_table.drag_slot_changed.connect(_drag_slot_changed)
	_table.drag_finished.connect(_drag_finished)
	_table.hand_drag_position.connect(_drag_moved)
	_table.swipe_discard.connect(_swipe_discard)
	_table.discard_drag_state_changed.connect(_on_discard_drag_state_changed)
	_dice = Dice.new()
	_dice.authoritative = false
	_dice.scale = Vector3.ONE * 2.25
	_board_world.add_child(_dice)
	_dice.hide()


func _setup_sound() -> void:
	_voice = VoiceController.new(_settings._path.get_base_dir().path_join("dongxiu-muted-players-v1.cfg"))
	add_child(_voice)
	_voice.bind_client(_client)
	_voice.status_changed.connect(_voice_status)
	_voice.speaker_preference_failed.connect(_speaker_preference_failed)
	_voice.name_mic_changed.connect(_refresh_identity_voice)
	_voice.speaker_changed.connect(func(_seat: int, _audible: bool):
		_speaker_error = ""
		_refresh_voice_status())
	_voice.set_directory_url(_online_url())
	_sound = SoundStage.new()
	add_child(_sound)
	_sound.dice_visual_requested.connect(_queue_dice_visual_ready)
	_sound.bind_client(_client, _voice)
	_apply_sound(_settings.profile())


func _apply_sound(profile: Dictionary) -> void:
	_sound.configure({"music_enabled": profile.music, "music_volume": profile.music_volume,
		"voice_enabled": profile.voice_enabled, "voice_volume": profile.voice_volume,
		"effects_enabled": profile.effects_enabled, "effects_volume": profile.effects_volume})
	_voice.set_gains(profile.microphone_gain, profile.speaker_gain)


func _apply_quality(value: String) -> void:
	var quality := MotionConfig.set_quality(value)
	if str(theme.get_meta("soft_finish", "")) != (quality if MotionConfig.is_soft(quality) else ""):
		_refresh_ui_theme()
	_sound.defer_dice_until_visual_ready = DisplayServer.get_name() != "headless" and bool(MotionConfig.value("transition", "dice_audio_wait_visual", true))
	_board_world.msaa_3d = Viewport.MSAA_2X if MotionConfig.is_detail(quality) else Viewport.MSAA_DISABLED
	var targets := [_table, _backdrop, _clock_face, _buttons, _settlement_names, _fx_stage,
		_win_feedback, _flip_reveal, _ting_overlay, _online_results]
	targets.append_array(_identities)
	if is_instance_valid(_settlement_names):
		targets.append_array(_settlement_names.badges)
	if is_instance_valid(_buttons):
		targets.append_array(_buttons.get_children())
	if is_instance_valid(_frame):
		for child in _frame.find_children("*", "", true, false):
			if child.has_method("apply_quality") and not targets.has(child):
				targets.append(child)
	for target in targets:
		if is_instance_valid(target) and not target.is_queued_for_deletion() and target.has_method("apply_quality"):
			# RoomBrowser already updates each of its preview tables.
			if target is TableView and target != _table and target.quality == value:
				continue
			target.apply_quality(quality)


func _refresh_ui_theme() -> void:
	theme = UI.build(_ui_scale_level)
	var menu_skin := MainLobbyBuilder.menu_theme(_ui_scale_level)
	for control in find_children("*", "Control", true, false):
		if control.theme and control.theme.has_meta("lobby_art"):
			control.theme = menu_skin


func _apply_ui_scale(level: int) -> void:
	if level == _ui_scale_level: return
	_ui_scale_level = level
	_refresh_ui_theme()
	UI.apply_control_scale(self, UI.scale_factor(level))
	_fit_menu_panel.call_deferred()


func _apply_display_preferences(profile: Dictionary) -> void:
	_apply_performance(profile.fps_cap, profile.smart_fps, profile.clear_priority)
	_apply_accessibility(profile.haptics, profile.reduce_motion)

func _apply_accessibility(haptics: bool, reduce_motion: bool) -> void:
	_haptics_enabled = haptics
	if MotionConfig.set_reduce_motion(reduce_motion):
		_apply_quality(MotionConfig.current_quality)

func _vibrate(milliseconds: int) -> void:
	if milliseconds > 0 and _haptics_enabled and OS.has_feature("mobile"):
		Input.vibrate_handheld(milliseconds)

func _apply_performance(fps_cap: int, smart_fps: bool, clear_priority: bool) -> void:
	var caps := MotionConfig.available_fps_caps(DisplayServer.screen_get_refresh_rate(), fps_cap)
	_fps_cap = mini(fps_cap, caps.back())
	_smart_fps = smart_fps
	_keyboard_focus_changed(get_viewport().gui_get_focus_owner())
	_wake_frame_rate()
	if MotionConfig.set_clear_priority(clear_priority):
		_apply_quality(MotionConfig.current_quality)

func _wake_frame_rate() -> void:
	_last_frame_activity = Time.get_ticks_msec()
	_fps_throttled = false
	if Engine.max_fps != _fps_cap: Engine.max_fps = _fps_cap

func _update_smart_fps(now: int) -> void:
	if _screen not in ["play", "settlement"] or not _smart_fps or _fps_cap <= 30: return
	if not _active_touches.is_empty() or _mouse_dragging or _transition.active or _table.has_active_motion() \
			or _dice.phase == "rolling" or _fx_stage.is_processing() or _win_feedback.visible or _flip_reveal.visible:
		_wake_frame_rate()
	elif not _fps_throttled and now - _last_frame_activity >= 2000:
		_fps_throttled = true
		Engine.max_fps = 30


func _apply_table_theme(profile: Dictionary) -> void:
	TileArt.apply_skin(str(profile.get("tile_skin", "classic")))
	if is_instance_valid(_table):
		var theme_id := str(profile.get("table_theme", "jade_classic"))
		if theme_id == TableTheme.RANDOM_TABLE:
			if _random_table_theme.is_empty(): _pick_table_theme()
			theme_id = _random_table_theme
		_table.apply_theme(theme_id, str(profile.get("tile_back", "jade")),
			str(profile.get("tile_back_style", "legacy")))


func _pick_table_theme() -> void:
	var themes: Array = TableTheme.TABLE_ORDER.duplicate()
	themes.erase(_random_table_theme)
	_random_table_theme = themes[_table_theme_rng.randi_range(0, themes.size() - 1)]


func _fit_safe_area(refit_table: bool = true) -> void:
	var insets := Vector4(18, 14, 18, 14)
	if OS.has_feature("mobile"):
		var physical := Vector2(get_window().size)
		var safe := Rect2(DisplayServer.get_display_safe_area())
		if physical.x > 0.0 and physical.y > 0.0 and safe.has_area():
			var scale_to_ui := size / physical
			insets.x += maxf(0.0, safe.position.x) * scale_to_ui.x
			insets.y += maxf(0.0, safe.position.y) * scale_to_ui.y
			insets.z += maxf(0.0, physical.x - safe.end.x) * scale_to_ui.x
			insets.w += maxf(0.0, physical.y - safe.end.y) * scale_to_ui.y
			insets.w = maxf(insets.w, 14.0 + _keyboard_height * scale_to_ui.y)
	_safe.offset_left = insets.x
	_safe.offset_top = insets.y
	_safe.offset_right = -insets.z
	_safe.offset_bottom = -insets.w
	if refit_table and is_instance_valid(_table) and _table.has_method("set_safe_insets"):
		var table_screen := _before_settings if _screen == "settings" and not _view.is_empty() else _screen
		if (table_layout_review or table_play_only) and table_screen in ["play","settlement","home","room"]: _table.set_safe_insets(insets-Vector4(14,10,14,10))
		else: _table.set_safe_insets(insets + Vector4(10, 56, 10, 20) if table_screen != "settlement" else insets + _settlement_names.table_insets())
	_fit_action_buttons.call_deferred()
	if table_play_only:
		_fit_play_badges(_identities)
		if _screen=="settlement":_fit_play_badges(_settlement_names.badges)
	if _screen == "settlement":
		_fit_settlement()
	_fit_profile_setup()
	_fit_menu_panel.call_deferred()
	_queue_hud_layout()


func _fit_modal_shades() -> void:
	var bounds := _safe.get_rect()
	var join_shade: ColorRect = _join_dialog.shade if is_instance_valid(_join_dialog) else null
	for shade in [_settings_shade, join_shade, _tutorial_overlay.clear_shade]:
		if not is_instance_valid(shade): continue
		shade.offset_left = -bounds.position.x
		shade.offset_top = -bounds.position.y
		shade.offset_right = size.x - bounds.end.x
		shade.offset_bottom = size.y - bounds.end.y


func _show(screen: String) -> void:
	if _screen == "settings" and screen != "settings":
		var saved := _settings.profile()
		_apply_ui_scale(int(saved.ui_scale))
		_apply_table_theme(saved)
		_apply_display_preferences(saved)
	_wake_frame_rate()
	var same_play_table := (_screen == "play" and screen == "settings") or (_screen == "settings" and _before_settings == "play" and screen == "play")
	if screen == "settings" and _screen == "connect":
		var browser: RoomBrowser = _online_results
		if is_instance_valid(browser) and browser.is_visible_in_tree() and is_instance_valid(browser._container):
			_lobby_backdrop = Control.new()
			_lobby_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_safe.add_child(_lobby_backdrop)
			_safe.move_child(_lobby_backdrop,0)
			_lobby_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			var rect := browser._container.get_global_rect()
			browser._container.reparent(_lobby_backdrop)
			browser._container.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
			browser._container.position = rect.position-_safe.global_position
			browser._container.size = rect.size
	elif screen != "settings" and is_instance_valid(_lobby_backdrop):
		var browser: RoomBrowser = _online_results
		if is_instance_valid(browser) and is_instance_valid(browser._container) and browser._container.get_parent() == _lobby_backdrop:
			browser._container.reparent(browser._stage)
			browser._container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_lobby_backdrop.queue_free()
		_lobby_backdrop = null
	if screen not in ["home", "connect"]:
		_clear_room_inspector()
	if is_instance_valid(_settings_exit):
		if _menu_pages.get("settings", {}).get("frame") == _settings_exit:
			UI.MotionFX.stop(_settings_exit.get_child(0))
			if is_instance_valid(_settings_shade):
				UI.MotionFX.stop(_settings_shade)
				_settings_shade.queue_free()
				_settings_shade = null
		else:
			_settings_exit.queue_free()
		_settings_exit.hide()
		_settings_exit.process_mode = Node.PROCESS_MODE_DISABLED
		_settings_exit = null
	if _screen == "settings" and is_instance_valid(_settings_shade):
		if screen == "settings":
			_settings_shade.hide()
			_settings_shade.queue_free()
			_settings_shade = null
		else:
			_retire_settings_panel()
	_retire_next_round()
	if screen != "settlement":
		_close_round_review()
	if screen != "play":
		_cancel_sort()
		_sort_wait_ack = false
	_cancel_identity_presses()
	_dismiss_leave(true)
	if is_instance_valid(_closing_leave):
		_closing_leave.hide()
		_closing_leave.queue_free()
	if is_instance_valid(_join_dialog):
		_frame.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
		_frame.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_INHERITED
		_join_dialog.hide()
		_join_dialog.queue_free()
		_join_dialog = null
	_screen = screen
	if screen != "play":
		_clear_tile_action()
		_on_discard_drag_state_changed(false, false)
		if is_instance_valid(_tutorial_overlay):
			_tutorial_overlay.hide()
	else:
		if is_instance_valid(_tutorial_overlay):
			_tutorial_overlay.visible = (_mode == "tutorial")
	_page_key = ""
	_page_controls.clear()
	_page_panel = null
	_page_content = null
	if is_instance_valid(_win_feedback) and screen not in ["play","settlement"]: _win_feedback.cancel()
	if screen != "play": _cancel_flip_reveal()
	if is_instance_valid(_fx_stage) and screen != "play":
		_fx_stage.clear_all()
		if screen != "settlement":
			_cancel_chicken_reveal()
	if is_instance_valid(_ting_overlay) and screen != "play":
		_ting_overlay.clear_all()
		if is_instance_valid(_table):
			_table.set_match_highlight("")
			_table.set_hint_tile(-1)
	if screen == "play":
		_cancel_chicken_reveal()
	_profile_setup = null
	_keyboard_focus_changed(get_viewport().gui_get_focus_owner())
	if OS.has_feature("mobile"):
		get_tree().quit_on_go_back = false
	if is_instance_valid(_directory) and screen != "connect":
		_directory.cancel()
	if _frame != _settings_exit:
		_frame.hide()
		_frame.process_mode = Node.PROCESS_MODE_DISABLED
	var cached := _select_menu_frame(screen)
	if cached.is_empty():
		for child in _frame.get_children():
			_frame.remove_child(child)
			child.queue_free()
	_frame.show()
	_frame.process_mode = Node.PROCESS_MODE_INHERIT
	_safe.move_child(_frame, 1 if is_instance_valid(_lobby_backdrop) else 0)
	_frame.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	_frame.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_INHERITED
	_status = null
	_record_button = null
	_record_status = null
	var settings_over_table := screen == "settings" and not _view.is_empty()
	var show_table := settings_over_table or screen in ["play", "settlement"] or (table_play_only and screen == "room") or (is_instance_valid(_transition) and _transition.active)
	if screen != "play" and is_instance_valid(_teaching):
		_teaching.cancel()
	_backdrop.table_background = show_table
	_board.visible = show_table
	if not _transition.active:
		_board.modulate.a = 1.0
		_board_world.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE if show_table else SubViewport.UPDATE_DISABLED
	_board.anchor_left = 0.0 if table_play_only else (0.59 if screen == "settlement" else 0.0)
	_frame.anchor_right = 1.0 if table_play_only else (0.59 if screen == "settlement" else 1.0)
	_frame.anchor_top=0.20 if table_play_only and screen=="settlement" else 0.0
	_frame.anchor_bottom=0.76 if table_play_only and screen=="settlement" else 1.0
	_hud.visible = screen == "play" and not table_layout_review
	if _hud.visible and not _transition.active:
		_fade_in_hud()
	_settlement_names.visible = screen == "settlement"
	if table_play_only:
		_settlement_names.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_navigation.visible=screen=="play" and not table_layout_review
	if is_instance_valid(_table):
		_table.visible = show_table
	if not show_table:
		_dice.hide()
	if not cached.is_empty():
		for field in cached.fields:
			var value: Variant = cached.fields[field]
			set(field, value.duplicate() if value is Dictionary else value)
		if is_instance_valid(_status): _status.text = _status_text
		if screen == "connect":
			MainLobbyBuilder.refresh_lobby_identity(self)
			_online_name.text = _settings.profile().nickname + "麻将局"
			_online_filter.text = ""
			_room_number.text = ""
			_discard_seconds.value = _settings.profile().discard_seconds
			_response_seconds.value = _settings.profile().response_seconds
			_online_options.set_expanded(false)
			_refresh_online(_online_rooms)
			if not _startup_loading: _search_online()
		elif screen == "room":
			_refresh_room()
			UI.focus_later(_ready_button)
		elif screen in ["profile_edit", "profile_setup"]:
			_profile_setup.reset_values(_settings.profile())
		elif screen == "settings":
			var profile := _settings.profile()
			var care_before := _settings.care_restore() if _settings_draft.is_empty() else _settings_care_draft
			profile.merge(_settings_draft, true)
			_settings_draft.clear()
			_settings_care_draft = {}
			_room_settings_panel.reset_values(profile, _can_edit_profile(), care_before)
			MainLobbyBuilder.refresh_settings_context(self)
	else: match screen:
		"home":
			_build_home()
		"profile_setup", "profile_edit":
			_build_profile_setup(screen == "profile_setup")
		"connect":
			_build_connection()
		"settings":
			_build_settings()
		"career":
			_build_career()
		"tutorial":
			_build_tutorial()
		"room":
			_table.prewarm_visuals()
			_build_room()
		"settlement":
			_build_settlement()
	if screen == "settings":
		var draft := _room_settings_panel.values()
		_apply_ui_scale(int(draft.ui_scale))
		_apply_table_theme(draft)
		_apply_performance(draft.fps_cap, draft.smart_fps, draft.clear_priority)
		_apply_accessibility(draft.haptics, draft.reduce_motion)
	if _ui_scale_level != 0:
		UI.apply_control_scale(_frame, UI.scale_factor(_ui_scale_level))
	if screen in ["home", "connect", "room", "career", "tutorial", "profile_setup", "profile_edit", "settings"]:
		if screen == "settings":
			_settings_shade = ColorRect.new()
			_settings_shade.color = Color.BLACK
			_safe.add_child(_settings_shade)
			_safe.move_child(_settings_shade, _frame.get_index())
			_settings_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			_fit_modal_shades()
			UI.MotionFX.animate_modal_in(_page_panel, _settings_shade)
			UI.MotionFX.animate_screen_in(_page_content)
		else:
			UI.MotionFX.animate_screen_in(_frame.get_child(0))
	if screen not in ["play","settlement"] and not (table_play_only and screen in ["home","room","connect"]):
		_page_key = _mode if screen=="connect" else PageLayout.canonical(screen)
		if PageLayout.PAGES.has(_page_key):
			_register_page(_frame,_page_key)
	_sync_foreground_controls()
	_sync_transition_view()
	_sync_telemetry()
	_fit_safe_area(not same_play_table)
	_remember_menu_page(screen)


func _select_menu_frame(screen: String) -> Dictionary:
	if screen not in ["connect", "room", "career", "profile_edit", "profile_setup", "settings"]:
		_frame = _transient_frame
		return {}
	var profile := _settings.profile()
	var signature := var_to_bytes([MotionConfig.current_quality if screen == "settings" else profile, _progress.stats if screen == "career" else {}])
	var cached: Dictionary = _menu_pages.get(screen, {})
	if not cached.is_empty():
		if screen == "settings" and cached.signature != signature:
			var panel: PanelContainer = cached.fields._page_panel
			panel.theme = MainLobbyBuilder.menu_theme(_ui_scale_level)
			panel.get_theme_stylebox("panel").shadow_size = 12 if UI.MotionFX.MotionConfig.value("panel", "shadow_enabled") else 0
			cached.signature = signature
		if cached.signature == signature:
			_frame = cached.frame
			return cached
		cached.frame.queue_free()
	_frame = CenterContainer.new()
	_frame.mouse_filter = MOUSE_FILTER_IGNORE
	_safe.add_child(_frame)
	_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu_pages[screen] = {"frame": _frame, "signature": signature, "fields": {}}
	return {}


func _remember_menu_page(screen: String) -> void:
	if not _menu_pages.has(screen): return
	var fields := {}
	for field in MENU_FIELDS + (LOBBY_FIELDS if screen == "connect" else ROOM_FIELDS if screen == "room" else ["_room_settings_panel"] if screen == "settings" else []):
		var value: Variant = get(field)
		fields[field] = value.duplicate() if value is Dictionary or value is Array else value
	_menu_pages[screen].fields = fields


func _sync_telemetry() -> void:
	if not is_instance_valid(_telemetry_bar):
		return
	var active := _screen in ["play", "settlement", "room"] and not table_layout_review
	_telemetry_bar.configure(active, _telemetry_metrics)


func _telemetry_metrics() -> Dictionary:
	if _mode == "online" and is_instance_valid(_client) and _client.mode == "online":
		var metrics := _client.connection_metrics()
		if _table_recovery != TableRecovery.NONE:
			metrics.state = "reconnecting"
			metrics.rtt_ms = -1
		return metrics
	if _mode == "online" and not _view.is_empty():
		var state := "reconnecting" if _table_recovery != TableRecovery.NONE else "disconnected"
		return {"active": true, "mode": _mode, "state": state, "rtt_ms": -1, "local_host": false}
	return {"active": false, "mode": _mode, "state": "local", "rtt_ms": -1, "local_host": false}

func _register_page(root:Control,page:String)->void:
	_page_key=page;_page_controls={}
	PageLayout.collect(root,_page_controls)
	for control in _page_controls.values():
		if not control.resized.is_connected(_queue_hud_layout):control.resized.connect(_queue_hud_layout)
	for scroll in PageLayout.scrolls(root):
		if scroll.has_meta("page_scroll_connected"):continue
		scroll.set_meta("page_scroll_connected",true)
		scroll.get_v_scroll_bar().value_changed.connect(func(_value):_queue_hud_layout())
		scroll.get_h_scroll_bar().value_changed.connect(func(_value):_queue_hud_layout())
	_queue_hud_layout()

func _register_modal(root:Control,page:String)->void:
	if _page_key==page:return
	_modal_page_key=_page_key;_modal_page_controls=_page_controls.duplicate()
	_register_page(root,page)

func _restore_modal_page()->void:
	_page_key=_modal_page_key;_page_controls=_modal_page_controls;_modal_page_controls={};_modal_page_key=""
	_queue_hud_layout()


func _panel(width: float) -> VBoxContainer:
	var panel := PanelContainer.new()
	_page_panel=panel;_page_width=width
	panel.theme = MainLobbyBuilder.menu_theme(_ui_scale_level)
	panel.add_theme_stylebox_override("panel", UI.elevated_card(Color("#102821f2"), 18, 22, Color("#b8954c"), 2,
		12 if UI.MotionFX.MotionConfig.value("panel", "shadow_enabled") else 0))
	_frame.add_child(panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 14)
	content.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	if _screen == "settings":
		panel.add_child(content)
	else:
		var scroll := ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.follow_focus = true
		panel.add_child(scroll)
		scroll.add_child(content)
	_page_content=content
	content.minimum_size_changed.connect(_fit_menu_panel)
	_fit_menu_panel.call_deferred()
	return content

func _retire_settings_panel() -> void:
	if _menu_pages.get("settings", {}).get("frame") == _frame:
		var leaving := _frame
		var shade := _settings_shade
		_settings_exit = leaving
		_safe.move_child(leaving, _safe.get_child_count() - 1)
		leaving.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
		leaving.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
		UI.MotionFX.animate_modal_out(_page_panel, shade, func():
			if is_instance_valid(leaving):
				leaving.hide()
				leaving.process_mode = Node.PROCESS_MODE_DISABLED
			if is_instance_valid(shade):
				if _settings_shade == shade: _settings_shade = null
				shade.queue_free()
			if _settings_exit == leaving: _settings_exit = null
		)
		return
	_settings_exit = Control.new()
	_safe.add_child(_settings_exit)
	_settings_exit.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_settings_exit.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	_settings_exit.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	_settings_shade.reparent(_settings_exit)
	_fit_modal_shades()
	_page_panel.reparent(_settings_exit)
	UI.MotionFX.animate_modal_out(_page_panel, _settings_shade, _settings_exit.queue_free)
	_settings_shade = null


func _fit_menu_panel() -> void:
	if not is_instance_valid(_page_content):
		return
	if not is_instance_valid(_page_panel):
		_page_content.get_parent().custom_minimum_size = _safe.size
		return
	var width := _page_width * UI.scale_factor(_ui_scale_level)
	var extent:=Vector2(minf(width,_safe.size.x),minf(_page_content.get_combined_minimum_size().y+56,_safe.size.y))
	if _screen == "settings": extent.y = _safe.size.y - 12
	if not _page_panel.custom_minimum_size.is_equal_approx(extent):_page_panel.custom_minimum_size=extent
	_queue_hud_layout()


func _enter_home() -> void:
	_mode = "online"
	_show("connect")
	_restore_recent_room.call_deferred()
	_update_manager.maybe_auto_check()

func _confirm_patch_boot() -> void:
	var boot := get_node_or_null("/root/PatchBoot")
	if boot == null: return
	boot.confirm_boot()
	if not str(boot.boot_message).is_empty():
		_ting_overlay.show_toast(str(boot.boot_message))
		if _screen in ["home", "connect"]:
			_set_status(str(boot.boot_message))

func _open_update_dialog(check_now: bool = false) -> void:
	if is_instance_valid(_join_dialog) and _join_dialog.opened:
		_join_dialog.close()
	_update_manager.configure(str(_settings.profile().get("update_manifest_url", "")))
	_update_dialog.open_dialog(_update_manager.snapshot())
	_frame.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	_frame.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	_register_modal(_update_dialog, "update")
	if check_now and _update_manager.state not in ["available", "downloading", "ready"]:
		_update_manager.check_updates()

func _close_update_dialog() -> void:
	if _update_dialog.visible:
		_update_dialog.close_dialog()
		return
	_frame.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	_frame.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_INHERITED
	if _page_key == "update": _restore_modal_page()

func _update_state_changed(snap: Dictionary) -> void:
	if is_instance_valid(_update_dialog): _update_dialog.apply_snapshot(snap)
	if is_instance_valid(_lobby_update_button):
		var available: bool = snap.state in ["available", "ready"]
		_lobby_update_button.text = "有新版" if available else "更新"
		_lobby_update_button.theme_type_variation = "PrimaryButton" if available else ""

func _update_check_finished(has_update: bool, snap: Dictionary) -> void:
	_update_state_changed(snap)
	if has_update and snap.automatic and not _startup_update_prompted and _screen in ["home", "connect"] and _view.is_empty() and DisplayServer.get_name() != "headless":
		_startup_update_prompted = true
		_open_update_dialog()

func _online_url() -> String:
	var configured:String=_settings.profile().directory_url
	if configured.is_empty() or configured.trim_suffix("/")=="https://dongxiu.fun":
		configured=str(ProjectSettings.get_setting("dongxiu/online_directory_url",""))
	return configured.strip_edges().trim_suffix("/")

func _fit_play_badges(badges:Array) -> void:
	MainLobbyBuilder.fit_play_badges(self, badges)


func _build_profile_setup(first: bool) -> void:
	MainLobbyBuilder.build_profile_setup(self, first)

func _fit_profile_setup() -> void:
	if is_instance_valid(_profile_setup):
		_profile_setup.fit(_safe.size, _keyboard_height > 0)


func _keyboard_focus_changed(control: Control) -> void:
	_poll_keyboard = OS.has_feature("mobile") and (control is LineEdit or control is TextEdit or _keyboard_height > 0)
	set_process(_poll_keyboard or (_smart_fps and _fps_cap > 30 and _screen in ["play", "settlement"]))


func _process(_delta: float) -> void:
	_update_smart_fps(Time.get_ticks_msec())
	if not _poll_keyboard: return
	var height := DisplayServer.virtual_keyboard_get_height()
	if height != _keyboard_height:
		_keyboard_height = height
		_fit_safe_area()
	if height == 0:
		_keyboard_focus_changed(get_viewport().gui_get_focus_owner())

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and not event.canceled: _active_touches[event.index] = true
		else: _active_touches.erase(event.index)
		_wake_frame_rate()
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT: _mouse_dragging = event.pressed
		_wake_frame_rate()
	elif event is InputEventScreenDrag or (event is InputEventMouseMotion and _mouse_dragging) or (event is InputEventKey and event.pressed):
		_wake_frame_rate()

func _exit_tree() -> void:
	Engine.max_fps = _original_fps_cap


func _build_home() -> void:
	MainLobbyBuilder.build_home(self)

func _open_career() -> void:
	_before_career = _screen if _screen in ["home", "connect"] else "connect"
	_show("career")


func _open_tutorial() -> void:
	_before_tutorial = _screen if _screen in ["home", "connect"] else "connect"
	_tutorial_stage_id = ""
	_show("tutorial")


func _open_profile_from_lobby() -> void:
	_stop_room_recovery()
	_before_settings = "connect"
	_before_profile = "connect"
	_show("profile_edit")

func _build_career() -> void:
	MainLobbyBuilder.build_career(self)


func _build_tutorial() -> void:
	MainLobbyBuilder.build_tutorial(self)

func _choose_mode(mode: String) -> void:
	if mode not in ["solo", "online"]: return
	_entry_origin = {}
	if is_instance_valid(_room_inspector):
		_room_inspector._reset()
		_room_inspector.queue_free()
		_room_inspector = null
	_stop_room_recovery()
	_mode = mode
	_restoring = false
	_set_status("")
	if mode == "solo":
		if not _require_service():
			return
		var profile := _profile()
		if not _client.start_solo(profile, _host_settings(profile)):
			_set_status("暂时无法开始单机牌局。")
		else:
			_start_seating()
	else:
		_show("connect")


func _build_connection() -> void:
	MainLobbyBuilder.build_connection(self)

func _entry(fields: GridContainer, label: String, hint: String) -> LineEdit:
	return MainLobbyBuilder.entry(self, fields, label, hint)

func _add_host_clocks(fields: GridContainer) -> void:
	MainLobbyBuilder.add_host_clocks(self, fields)

func _seconds_field(fields: GridContainer, title: String, seconds: int) -> SpinBox:
	return MainLobbyBuilder.seconds_field(self, fields, title, seconds)

func _room_clocks() -> Dictionary:
	var values := {"discard_seconds": int(_discard_seconds.value), "response_seconds": int(_response_seconds.value)}
	_settings.update(values)
	return {"discard_ms": values.discard_seconds * 1000, "response_ms": values.response_seconds * 1000}


func _valid_room_number(number: String) -> bool:
	if number.length() < 4 or number.length() > 8:
		return false
	for code in number.to_utf8_buffer():
		if code < 48 or code > 57:
			return false
	return true


func _configure_directory() -> bool:
	return OnlineSessionFlow.configure_directory(self)


func _search_online() -> void:
	OnlineSessionFlow.search_online(self)


func _create_online() -> void:
	OnlineSessionFlow.create_online(self)


func _open_join_dialog() -> void:
	OnlineSessionFlow.open_join_dialog(self)


func _find_online(number: String) -> void:
	OnlineSessionFlow.find_online(self, number)


func _refresh_online(rooms: Array) -> void:
	OnlineSessionFlow.refresh_online(self, rooms)


func _draw_online_rooms() -> void:
	OnlineSessionFlow.draw_online_rooms(self)


func _join_online(room: Dictionary) -> void:
	OnlineSessionFlow.join_online(self, room)


func _select_room_seat(room: Dictionary, seat: int) -> void:
	OnlineSessionFlow.select_room_seat(self, room, seat)

func _inspect_endpoint(room: Dictionary) -> void:
	OnlineSessionFlow.inspect_endpoint(self, room)

func _clear_room_inspector() -> void:
	OnlineSessionFlow.clear_room_inspector(self)

func _show_inspected_room(room: Dictionary) -> void:
	OnlineSessionFlow.show_inspected_room(self, room)

func _join_endpoint(room: Dictionary) -> void:
	OnlineSessionFlow.join_endpoint(self, room)


func _directory_failed(message: String) -> void:
	OnlineSessionFlow.directory_failed(self, message)


func _profile() -> Dictionary:
	var profile := _settings.profile()
	profile.player_id = _settings.player_id()
	profile.mode = _mode
	return profile


func _host_settings(profile: Dictionary) -> Dictionary:
	var settings := {
		"difficulty": profile.difficulty,
		"seat_difficulties": profile.get("seat_difficulties", [[], [], [], []]),
		"external_presentation": true,
	}
	var directory := str(profile.directory_url).strip_edges().trim_suffix("/")
	if not directory.is_empty():
		settings.record_url = directory + "/v1/records"
	return settings


func _require_service() -> bool:
	if not is_instance_valid(_client):
		_set_status("游戏服务未启动。")
		return false
	if _settings.player_id().is_empty():
		_set_status("本机玩家资料无法创建。")
		return false
	return true


func _add_status(parent: Container) -> void:
	_status = UI.label(_status_text, 17, UI.MUTED)
	_status.set_meta("page_label","页面提示")
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(_status)


func _set_status(message: String) -> void:
	_status_text = message
	if is_instance_valid(_status):
		_status.text = message
	elif _screen == "play" and _table_recovery == TableRecovery.NONE and not message.is_empty():
		_table_message.text = message


func _open_settings() -> void:
	if is_instance_valid(_leave_overlay) or _waiting_for_foreground():
		return
	_stop_room_recovery()
	_before_settings = _screen
	if _screen == "play":
		_cancel_table_input()
	_pause_solo(true)
	_show("settings")


func _can_edit_profile() -> bool:
	return _before_settings in ["home","connect"] and _view.is_empty()


func _build_settings() -> void:
	MainLobbyBuilder.build_settings(self)

func _sync_settings_operation()->void:
	if _screen=="settings" and is_instance_valid(_room_settings_panel):
		_room_settings_panel.show_operation_reminder(_mode not in ["solo", "tutorial"] and not _waiting_for_foreground() and not _auto_play_active() and not _choices().get("actions",[]).is_empty())

func _can_edit_room_settings() -> bool:
	if _mode == "tutorial":
		return false
	var room: Dictionary = _view.get("room", {})
	var seat: int = _view.get("seat", -1)
	return not room.is_empty() and seat in range(4) and room.get("owner_player_id", "") == room.seats[seat].player_id

func _sync_room_settings() -> void:
	if not is_instance_valid(_room_settings_panel):
		return
	if not _view.is_empty():
		_room_settings_panel.apply_room(_view.room, _can_edit_room_settings())
	else:
		var prof := _settings.profile()
		_room_settings_panel.apply_room({"difficulty": prof.difficulty, "seat_difficulties": prof.seat_difficulties}, true)


func _close_settings() -> void:
	_show(_before_settings)
	_pause_solo(false)
	if not _view.is_empty():
		_update_screen()
		_request_teaching()


func _pause_solo(value: bool) -> void:
	if _mode != "solo" or not is_instance_valid(_client):
		return
	value = value or _application_paused or _screen in ["settings", "profile_edit"]
	_client.set_paused(value)
	if is_instance_valid(_table):
		_table.process_mode = Node.PROCESS_MODE_DISABLED if value else Node.PROCESS_MODE_INHERIT


func _notification(what: int) -> void:
	if not is_node_ready():
		return
	if _startup_loading:
		if what in [NOTIFICATION_WM_GO_BACK_REQUEST, NOTIFICATION_WM_CLOSE_REQUEST]: get_tree().quit()
		return
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_go_back()
	elif what == NOTIFICATION_WM_CLOSE_REQUEST:
		if is_instance_valid(_client): await _client.leave()
		get_tree().quit()
	elif what == NOTIFICATION_APPLICATION_PAUSED:
		if _application_paused: return
		_application_paused = true
		_active_touches.clear()
		_mouse_dragging = false
		if not _view.is_empty() and _mode == "online":
			_cancel_table_input()
		_client.set_application_away(true)
		_sync_foreground_controls()
		_stop_room_recovery(true)
		_pause_solo(true)
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		var wake_recovery := _application_paused
		_application_paused = false
		_wake_frame_rate()
		if _transition.active:
			_transition.finish_on_resume()
			if _hud_fade:
				_hud_fade.kill()
			_hud.modulate.a = 1.0
		_client.set_application_away(false)
		_sync_foreground_controls()
		if wake_recovery:
			_verify_recent_room()
		if _screen != "settings":
			_pause_solo(false)


func _waiting_for_foreground() -> bool:
	return _table_recovery != TableRecovery.NONE or (_mode == "online" and not _view.is_empty() and _client.waiting_for_foreground_view())


func _cancel_table_input() -> void:
	_cancel_identity_presses()
	_table._cancel_press()
	_clear_tile_action()
	_order.cancel_drag()
	_order.clear_selection()
	_drag_position = []
	if _screen == "play": _apply_order()
	# A button held before loss of input must not activate after the table reopens.
	for button: BaseButton in find_children("*", "BaseButton", true, false):
		if button.is_visible_in_tree() and not button.disabled and button.get_draw_mode() in [BaseButton.DRAW_PRESSED, BaseButton.DRAW_HOVER_PRESSED]:
			button.disabled = true
			button.disabled = false


func _sync_foreground_controls() -> void:
	var waiting := _waiting_for_foreground()
	_foreground_shade.display(waiting, _table_recovery != TableRecovery.NONE, _table_recovery == TableRecovery.CLOSED,
		_screen in ["home", "connect"] and _view.is_empty())
	if waiting:_register_modal(_foreground_shade,"reconnect")
	elif _page_key=="reconnect":_restore_modal_page()
	_safe.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED if waiting else Control.FOCUS_BEHAVIOR_INHERITED
	var flip_active := is_instance_valid(_flip_reveal) and _flip_reveal.visible
	var table_input := _screen=="play" and not waiting and not is_instance_valid(_leave_overlay) and not _transition.active and not flip_active
	_table.set_process_input(table_input)
	_table.set_process_unhandled_input(table_input)
	if _screen == "play": _refresh_actions()
	if is_instance_valid(_telemetry_bar) and _telemetry_bar.visible:
		_telemetry_bar.refresh_now()


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not event.is_echo() and _screen not in ["home", "profile_setup"]:
		get_viewport().set_input_as_handled()
		_go_back()


func _go_back() -> void:
	if _screen == "settings" and _room_settings_panel.dismiss_option_popup():
		return
	if is_instance_valid(_join_dialog) and _join_dialog.opened:
		_join_dialog.close()
		return
	if is_instance_valid(_update_dialog) and _update_dialog.visible:
		_close_update_dialog()
		return
	if _table_recovery != TableRecovery.NONE:
		return
	if is_instance_valid(_leave_overlay):
		_dismiss_leave()
		return
	if is_instance_valid(_flip_reveal) and _flip_reveal.visible:
		_flip_reveal.finish_now()
		return
	if _screen == "play" and _mode == "tutorial" and _tutorial_overlay.return_from_peek():
		return
	match _screen:
		"play": _request_leave()
		"profile_setup":
			if _keyboard_height > 0:
				DisplayServer.virtual_keyboard_hide()
			elif is_instance_valid(_profile_setup) and is_instance_valid(_profile_setup._nickname) and _profile_setup._nickname.has_focus():
				_profile_setup._nickname.release_focus()
			elif OS.has_feature("mobile"):
				var now := Time.get_ticks_msec()
				if now - _last_back_ms < 2000:
					get_tree().quit()
				else:
					_last_back_ms = now
					if is_instance_valid(_ting_overlay):
						_ting_overlay.show_toast("再按一次返回键退出游戏", 1.8)
		"profile_edit":
			if _keyboard_height > 0:
				DisplayServer.virtual_keyboard_hide()
			elif is_instance_valid(_profile_setup) and is_instance_valid(_profile_setup._nickname) and _profile_setup._nickname.has_focus():
				_profile_setup._nickname.release_focus()
			else:
				_show(_before_profile)
		"settings": _close_settings()
		"career": _show(_before_career)
		"tutorial": _show(_before_tutorial)
		"settlement":
			if _settlement_peeking:
				_toggle_settlement_peek()
			else:
				_request_leave()
		"room":
			if not _view.get("settlement", {}).is_empty(): _return_to_settlement()
			else: _back_home()
		"connect":
			if is_instance_valid(_online_options) and _online_options.expanded:
				_online_options.set_expanded(false)
			elif OS.has_feature("mobile"):
				var now := Time.get_ticks_msec()
				if now - _last_back_ms < 2000:
					if is_instance_valid(_client): await _client.leave()
					get_tree().quit()
				else:
					_last_back_ms = now
					if is_instance_valid(_ting_overlay):
						_ting_overlay.show_toast("再按一次返回键退出游戏", 1.8)
					else:
						_set_status("再按一次返回键退出游戏")


func _request_leave() -> void:
	if _mode == "tutorial":
		_exit_tutorial_to_map()
		return
	if is_instance_valid(_leave_overlay):
		return
	_cancel_identity_presses()
	var room: Dictionary = _view.get("room", {})
	if not room.get("rolling", false) and int(room.get("phase", -1)) != Room.Phase.IN_ROUND:
		_back_home()
		return
	_leave_focus = get_viewport().gui_get_focus_owner()
	_order.cancel_drag()
	_drag_position = []
	_apply_order()
	_table._cancel_press()
	_table.set_process_input(false)
	_table.set_process_unhandled_input(false)
	_board_mouse_filter = _board.mouse_filter
	_board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	_build_leave_overlay()

func _build_leave_overlay()->void:
	if is_instance_valid(_closing_leave):
		_closing_leave.hide()
		_closing_leave.queue_free()
	LeaveConfirmOverlay.build(self)

func _dismiss_leave(immediate := false) -> void:
	if not is_instance_valid(_leave_overlay):
		return
	_closing_leave = _leave_overlay
	if immediate:
		_closing_leave.hide()
		_closing_leave.queue_free()
	else:
		_leave_overlay.dismiss()
	_leave_overlay = null
	if _page_key=="leave":_restore_modal_page()
	_board.mouse_filter = _board_mouse_filter
	_hud.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	_sync_foreground_controls()
	var focus_ref: WeakRef = weakref(_leave_focus) if is_instance_valid(_leave_focus) else null
	(func():
		var previous_focus: Control = focus_ref.get_ref() if focus_ref else null
		if _screen in ["play", "settlement"] and not is_instance_valid(_leave_overlay) and is_instance_valid(previous_focus) and previous_focus.is_inside_tree() and previous_focus.is_visible_in_tree():
			if not previous_focus is BaseButton or not previous_focus.disabled:
				previous_focus.grab_focus()
	).call_deferred()
	_leave_focus = null


func _build_room() -> void:
	MainLobbyBuilder.build_room(self)

func _refresh_room() -> void:
	MainLobbyBuilder.refresh_room(self)

func _move_seat(seat: int) -> void:
	if not _client.move_to_empty_seat(seat):
		_set_status("暂时无法换座。")

func _open_seat_picker() -> void:
	var room: Dictionary = _view.get("room", {})
	if _mode == "solo" or room.is_empty() or room.get("rolling", false) or int(room.phase) == Room.Phase.IN_ROUND:
		return
	_show("room")

func _return_to_settlement() -> void:
	TableSettlementFlow.return_to_settlement(self)


func _toggle_ready() -> void:
	if _view.room.get("requires_start",false):
		if not _client.start_first_round(): _set_status("只有房主可以开始第一局。")
		return
	var ready: bool = _view.room.seats[int(_view.seat)].ready
	if not _client.set_ready(not ready):
		_set_status("无法更改准备状态。")


func _build_hud() -> void:
	MainLobbyBuilder.build_hud(self)

func _view_changed(view: Dictionary) -> void:
	if view.is_empty() or not view.has("room"):
		return
	var hot := _table_recovery != TableRecovery.NONE
	if hot:
		if _table_recovery != TableRecovery.RETRYING or not _restoring:
			return
		if _client.waiting_for_foreground_view():
			if view.get("presence", {}).get("needs_ack", false) and _recovery_timer.is_stopped():
				_recovery_timer.start(GameClient.CONNECT_TIMEOUT_MS / 1000.0)
			return
		var seat: int = view.get("seat", -1)
		if view.room.room_instance_id != _recovery_ticket.get("room_instance_id") or seat not in range(4) or view.room.seats[seat].player_id != _recovery_ticket.get("player_id"):
			return
		if int(view.room.phase) == Room.Phase.IN_ROUND and view.get("round", {}).get("viewer_seat", -1) != seat:
			return
		_table_recovery = TableRecovery.NONE
	var prev_room: Dictionary = _view.get("room", {})
	if prev_room.get("room_instance_id") != view.room.room_instance_id:
		_speaker_error = ""
		# Each room's authority starts numbering its visible throws from one.
		_dice.hide()
		_dice.roll_id = 0
	var round_changed: bool = prev_room.get("room_instance_id") != view.room.room_instance_id or int(prev_room.get("round_number", -1)) != int(view.room.get("round_number", -1))
	var seat_changed: bool = not _view.is_empty() and int(_view.get("seat", -1)) != int(view.get("seat", -1))
	if round_changed or seat_changed:
		_shown_cues.clear()
		_completed_presentation.clear()
		_action_key = {"reset": true}
	var entering_room: bool = _mode == "online" and is_instance_valid(_client) and _client.mode == "online" and not _client.ticket.is_empty() and not _restoring and prev_room.get("room_instance_id") != view.room.room_instance_id
	_view = view.duplicate(true)
	_sync_room_settings()
	var was_waiting := _foreground_shade.waiting_for_room
	_sync_foreground_controls()
	if _waiting_for_foreground(): return
	if was_waiting:
		_restore_display_next = true
		_published_display = []
		if hot or _round_projection != view.get("round", {}):
			_table.apply_view({})
	if _auto_play_active():
		_clear_tile_action()
	if _restoring:
		_restore_display_next = true
		_recovery_timer.stop()
		_recovery_ticket.clear()
	_restoring = false
	_clock = _view.get("clock", {})
	var round_view: Dictionary = _view.get("round", {})
	var room: Dictionary = view.get("room", {})
	var rolling: bool = room.get("rolling", false)
	if rolling or int(room.get("phase", -1)) == Room.Phase.IN_ROUND:
		var theme_round := [room.room_instance_id, int(room.get("round_number", 0)) + int(rolling)]
		if theme_round != _table_theme_round:
			_table_theme_round = theme_round
			_pick_table_theme()
			var profile := _settings.profile()
			if profile.table_theme == TableTheme.RANDOM_TABLE:
				_apply_table_theme(profile)
	var presentation: Dictionary = _view.get("presentation", {})
	if not presentation.is_empty():
		_presentation_required(presentation)
	var dice: Dictionary = _view.get("dice", {})
	if not dice.is_empty():
		_dice_changed(dice)
	if round_view != _round_projection or was_waiting:
		var prev_round := _round_projection
		var won_now: bool = round_view.get("phase") == "settled" and prev_round.get("phase", "") not in ["", "settled"] and not was_waiting
		var new_prompt: bool = round_view.get("prompt_id") != prev_round.get("prompt_id")
		_round_projection = round_view.duplicate(true)
		if not _sort_scope_cache.is_empty() and _sort_scope_cache != _sort_scope(): _cancel_sort()
		if new_prompt:
			_set_teaching_advice("")
			if _tile_action.is_empty() and is_instance_valid(_table):
				_table.set_hint_tile(-1)
		_render_table(round_view)
		if not _tile_action.is_empty():
			var choices: Dictionary = round_view.get("choices", {})
			var ids: Array = choices.get(_tile_action + "_ids", [])
			if not choices.get("actions", []).has(_tile_action) or ids.is_empty():
				_clear_tile_action()
			else:
				_table.set_hint_tiles(ids)
		_refresh_smart_assist()
		if not was_waiting and not prev_round.is_empty():
			_trigger_action_fx(prev_round, round_view)
		if won_now and _mode != "tutorial":
			var finish_key := str(view.room.room_instance_id) + "/" + str(view.room.round_number)
			var round_result: Dictionary = round_view.get("result", {})
			_start_flip_reveal(finish_key, round_result)
			_show_win_feedback.call_deferred(round_result, finish_key)
	_update_screen()
	if _sort_wait_ack and not _choices().get("actions",[]).has("self_win"):
		_sort_wait_ack = false
		if _screen == "play" and (int(_round_projection.get("prompt_id",-1)) == _sort_decline_prompt or _sort_decline_ready): _start_sort()
	if _screen == "play" and _mode != "tutorial":
		_request_teaching()
	_sync_settings_operation()
	if entering_room: _start_seating()
	_sync_transition_view()

func _start_seating() -> void:
	if _view.is_empty() or _transition.active or _application_paused: return
	_begin_table_transition(true)
	_cancel_table_input()
	_sync_foreground_controls()

func _begin_table_transition(entering: bool) -> void:
	_table.prewarm_visuals()
	_board_fade_from = 0.0 if entering else _board.modulate.a
	_transition.begin(_table,_view.room.seats,int(_view.seat),entering,_entry_origin,_board.get_global_rect())
	_sync_transition_view()
	_fade_board(0.0)

func _fade_board(amount: float) -> void:
	_board.modulate.a = lerpf(_board_fade_from, 1.0 if _transition.entering else 0.0, amount)
	# An entirely transparent container can be culled during its GPU warmup frame.
	_board_world.render_target_update_mode = SubViewport.UPDATE_ALWAYS if _transition.entering and _board.modulate.a == 0.0 else SubViewport.UPDATE_WHEN_VISIBLE
	_queue_dice_visual_ready()

func _fade_in_hud() -> void:
	if _hud_fade:
		_hud_fade.kill()
	_hud.modulate.a = 0.0
	_hud_fade = _hud.create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_hud_fade.tween_property(_hud, "modulate:a", 1.0, UI.MotionFX.MotionConfig.section("transition").crossfade_duration)

func _sync_transition_view() -> void:
	if not is_instance_valid(_transition) or not _transition.active:return
	_board.show()
	_table.show()
	_backdrop.show()
	_frame.visible = _screen == "settings"
	_hud.hide()
	_settlement_names.hide()

func _transition_finished(entering: bool) -> void:
	if not entering or _leaving:return
	_frame.show()
	_update_screen()
	_hud.visible = _screen=="play" and not table_layout_review
	if _hud.visible:
		_fade_in_hud()
	_backdrop.table_background = _board.visible
	_sync_foreground_controls()


func _update_screen() -> void:
	TableSettlementFlow.update_screen(self)


func _render_table(round_view: Dictionary) -> void:
	if not is_instance_valid(_table) or round_view.is_empty():
		return
	if round_view.get("phase") == "settled" and _view.has("settlement"):
		var final_view := round_view.duplicate(true)
		final_view.viewer_seat = _settlement_viewer()
		_table.apply_view(final_view, {})
		return
	if round_view.get("phase") == "dice":
		_table.show_full_wall(int(_view.seat))
		_queue_dice_visual_ready()
		_update_restore_button()
		return
	if int(round_view.get("prompt_id", -1)) < 0:
		return
	var mine: Dictionary = round_view.players[int(_view.seat)]
	_order.sync_hand(_view.room.room_instance_id, int(_view.room.round_number), int(round_view.prompt_id), mine.hand, int(mine.draw_id))
	if _restore_display_next and mine.get("display", {}).has("own_keys"):
		_order.restore_shared(mine.display)
		_restore_display_next = false
	_arrange_hand(round_view)
	if not round_view.get("last_discard", {}).is_empty() or round_view.phase == "settled":
		_dice.hide()
	_layout_warning = ""
	_table.apply_view(round_view, _take_display_order())
	_publish_display()


func _arrange_hand(round_view: Dictionary) -> void:
	_insert_plan = {}
	if int(round_view.get("prompt_id", -1)) < 0 or round_view.get("phase") == "settled":
		return
	var display := _order.view()
	if display.get("draw_merged",false) or (not _restore_scope.is_empty() and _restore_scope == _sort_scope()): return
	if int(display.dragged_id) >= 0:
		return
	var profile := _settings.profile()
	var result := _arrangement.arrange(round_view, display, profile.hand_priority, profile.novice)
	if result.has("slots"):
		if display.manual:
			if not result.get("insertion", {}).is_empty(): _order.apply_manual_insertion(result.slots)
		else: _order.apply_auto_slots(result.slots)
		_insert_plan = result.get("insertion", {})


func _dice_changed(pose: Dictionary) -> void:
	if _waiting_for_foreground(): return
	if not _dice.apply_snapshot(pose):
		return
	var round_view: Dictionary = _view.get("round", {})
	var first_discard_pending: bool = round_view.get("last_discard", {}).is_empty() and round_view.get("phase", "") != "settled"
	_dice.visible = (_screen in ["play","settings"] or _view.get("room", {}).get("rolling", false)) and first_discard_pending and pose.get("phase", "") in ["rolling", "settled"]
	_queue_dice_visual_ready()

func _dice_drawable() -> bool:
	return (not _leaving and not _application_paused
		and _board.is_visible_in_tree() and _board.modulate.a > 0.0
		and _table.is_visible_in_tree() and _dice.is_visible_in_tree())

func _queue_dice_visual_ready() -> void:
	if _sound._pending_dice_roll and _dice_drawable() and not RenderingServer.frame_post_draw.is_connected(_dice_frame_drawn):
		RenderingServer.frame_post_draw.connect(_dice_frame_drawn, CONNECT_ONE_SHOT)

func _dice_frame_drawn() -> void:
	if _dice_drawable():
		_sound.notify_dice_visual_ready()


func _refresh_hud() -> void:
	var round_view: Dictionary = _round_projection
	var room: Dictionary = _view.room
	var turn := int(round_view.get("turn", -1))
	var mine := int(_view.seat)
	var phase: String = str(round_view.get("phase", ""))
	var auto_play := _auto_play_active()
	var active_round := phase in ["dealt", "turn", "response", "ready_draw"]
	var auto_on := auto_play and active_round
	_auto_play_button.text = "代打中 · 取消" if auto_play else "AI代打"
	_auto_play_button.disabled = (not active_round) or (_mode == "tutorial")
	_teaching_advice.visible = _screen == "play" and _teaching_enabled and not auto_on and not _teaching_status.text.is_empty()
	if _auto_play_style_active != auto_play:
		_auto_play_style_active = auto_play
		_auto_play_button.theme_type_variation = &"PrimaryButton" if auto_play else &""
	if is_instance_valid(_wall_pill) and is_instance_valid(_wall_count_label):
		var show_wall := phase in ["dealt", "turn", "response", "ready_draw"]
		_wall_pill.visible = show_wall
		if show_wall:
			var remain := maxi(0, int(round_view.get("wall_remaining", round_view.get("wall_slots", []).size())))
			_wall_count_label.text = "余 %d 张" % remain
			_wall_count_label.add_theme_color_override("font_color", Color("#ffae78") if remain <= 10 else Color("#f4e5bc"))
	_refresh_voice_status()
	var dealer := int(round_view.get("dealer", -1))
	for position in 4:
		var seat := posmod(mine - position, 4)
		var member: Dictionary = room.seats[seat]
		var flags := PackedStringArray()
		var rows: Array = round_view.get("players", [])
		var seat_ready := rows.size() == 4 and bool(rows[seat].ready)
		if int(member.ai_id) >= 0:
			var resolved_bots: Array = room.get("resolved_seat_difficulties", [])
			var bot_style: String = str(resolved_bots[seat]) if resolved_bots.size() == 4 else AiPlayer.seat_difficulty(str(room.get("difficulty", "medium")), int(member.ai_id), str(room.get("room_instance_id", "")))
			flags.append(AiPlayer.display_name(bot_style))
		elif member.get("away", not member.connected):
			flags.append("暂离")
		var context := {"room_instance_id": room.room_instance_id, "seat": seat, "player_id": member.player_id}
		var interactive := (_mode not in ["solo", "tutorial"]) and not VoiceController.remote_player_id(member).is_empty()
		_identities[position].show_player(member, flags, seat == turn and phase == "turn", context, interactive)
		_identities[position].set_role_seals(seat == dealer, seat_ready)
		_identities[position].tooltip_text = "点击名字或分数开关麦克风" if seat == mine else "点击名字或分数切换收听/静音"
	_refresh_identity_voice()
	var remaining := int(_clock.get("remaining_ms", -1))
	_timer.text = str(int(ceilf(remaining / 1000.0))) if remaining >= 0 else ""
	_timer.modulate = Color("#ffd0c1") if _clock.get("reminder", false) else Color.WHITE
	var clock_suppressed := (_mode == "tutorial") or _auto_play_active() or _waiting_for_foreground() or is_instance_valid(_leave_overlay) or _transition.active
	_clock_face.show_clock(_clock, round_view, mine, clock_suppressed)
	_refresh_actions()
	_show_table_notice()
	_update_restore_button()
	_queue_hud_layout()


func _auto_play_active() -> bool:
	return not _view.is_empty() and _view.room.seats[int(_view.seat)].get("auto_play", false)


func _toggle_auto_play() -> void:
	if _screen != "play" or is_instance_valid(_leave_overlay) or _waiting_for_foreground():
		return
	if not _client.set_auto_play(not _auto_play_active()):
		_set_status("代打状态暂时无法更改，请重试。")


func _toggle_microphone() -> void:
	if _screen != "play" or is_instance_valid(_leave_overlay) or _waiting_for_foreground() or not is_instance_valid(_voice) or _mode in ["solo", "tutorial"]:
		return
	_speaker_error = ""
	if _mode == "online":
		_voice.set_directory_url(_online_url())
	var want_on: bool = not _voice.microphone_requested()
	_voice.set_microphone(want_on)
	_refresh_voice_status()
	if is_instance_valid(_ting_overlay):
		var msg := _voice.message if not _voice.message.is_empty() else ("麦克风已开启" if want_on else "麦克风已关闭")
		_last_voice_toast = msg
		_ting_overlay.show_toast(msg, 1.8)


func _voice_status(_recording: bool, message: String) -> void:
	_refresh_voice_status()
	_refresh_identity_voice()
	if _screen == "play" and is_instance_valid(_ting_overlay) and not message.is_empty() and message != _last_voice_toast:
		if message != "麦克风已关闭" or _last_voice_toast == "麦克风已开启":
			_last_voice_toast = message
			_ting_overlay.show_toast(message, 1.8)


func _speaker_preference_failed(message: String) -> void:
	_speaker_error = message
	_refresh_voice_status()


func _cancel_identity_presses() -> void:
	for badge in _identities:
		badge.cancel_press()


func _identity_pressed(context: Dictionary) -> void:
	if _screen != "play" or is_instance_valid(_leave_overlay) or _waiting_for_foreground() or _mode in ["solo", "tutorial"] or _view.is_empty():
		return
	var seat: int = context.seat
	var room: Dictionary = _view.room
	if room.room_instance_id != context.room_instance_id or seat not in range(room.seats.size()):
		return
	if VoiceController.remote_player_id(room.seats[seat]) != context.player_id:
		return
	if seat == int(_view.seat):
		_toggle_microphone()
	else:
		var next_enabled: bool = not _voice.speaker_enabled(seat)
		if _voice.set_speaker_enabled(seat, next_enabled, context.player_id):
			_speaker_error = ""
			_refresh_voice_status()
			if is_instance_valid(_ting_overlay):
				var nick := str(room.seats[seat].get("nickname", "该玩家"))
				_ting_overlay.show_toast(("已恢复收听 %s" if next_enabled else "已取消收听 %s") % nick, 1.5)


func _refresh_identity_voice() -> void:
	if not is_instance_valid(_voice):
		return
	var multiplayer_active := _mode != "solo" and not _view.is_empty()
	var seats: Array = _view.get("room", {}).get("seats", []) if multiplayer_active else []
	for badge in _identities:
		var seat: int = badge.context.get("seat", -1)
		var local: bool = seat == _view.get("seat", -2)
		var pid := str(badge.context.get("player_id", ""))
		var has_human := multiplayer_active and seat in range(seats.size()) and not VoiceController.remote_player_id(seats[seat]).is_empty()
		var mic_on: bool = _voice.name_mic_active(seat)
		var mic_pending: bool = local and not mic_on and _voice.microphone_requested()
		var muted: bool = not local and not _voice.speaker_enabled_for(pid)
		badge.set_mic_active(mic_on, muted)
		badge.set_voice_indicator(has_human, local, mic_on, muted, mic_pending)
		if local:
			badge.tooltip_text = ("麦克风已开启（点击关闭）\n" if mic_on else "麦克风已关闭（点击开启）\n") + _voice_status_text
		elif has_human:
			badge.tooltip_text = "已取消收听，点击恢复收听" if muted else "正在收听，点击取消收听"
		else:
			badge.tooltip_text = ""


func _refresh_voice_status() -> void:
	if not is_instance_valid(_voice):
		return
	_voice_status_text = _speaker_error if not _speaker_error.is_empty() else _voice.message
	_refresh_identity_voice()


func _toggle_teaching() -> void:
	if is_instance_valid(_leave_overlay) or _waiting_for_foreground():
		return
	_teaching_enabled = not _teaching_enabled
	_teaching_button.text = "关闭教打" if _teaching_enabled else "开启教打"
	if _teaching_enabled:
		_request_teaching()
	else:
		_teaching.cancel()
		_set_teaching_advice("")
		if is_instance_valid(_table):
			_table.set_hint_tile(-1)


func _request_teaching() -> void:
	if not _teaching_enabled or _screen != "play" or not is_instance_valid(_teaching):
		return
	if _choices().is_empty():
		_teaching.cancel()
		_set_teaching_advice("")
		if is_instance_valid(_table):
			_table.set_hint_tile(-1)
		return
	var coach_view := _view
	var coach_level := AiPlayer.strongest_difficulty()
	if str(_view.get("room", {}).get("difficulty", "")) != coach_level:
		coach_view = _view.duplicate(false)
		var room_copy: Dictionary = _view.room.duplicate(false)
		room_copy["difficulty"] = coach_level
		coach_view["room"] = room_copy
	if _teaching.recommend(coach_view):
		if _teaching_status.text.is_empty(): _set_teaching_advice("正在分析")

func _set_teaching_advice(text: String, action: String = "", tile_id: int = -1, detail: Dictionary = {}, opponent_notes: Array = []) -> void:
	_teaching_status.text = text
	_teaching_advice.visible = _screen == "play" and _teaching_enabled and not _auto_play_active() and not text.is_empty()
	_recommended_action = action
	_recommended_tile = tile_id
	if is_instance_valid(_teaching_tile_card) and is_instance_valid(_teaching_tile_face):
		var rec_val := _find_tile_value(tile_id)
		var tex := TileArt.face(rec_val) if not rec_val.is_empty() else null
		_teaching_tile_face.texture = tex
		_teaching_tile_card.visible = tex != null and _teaching_advice.visible
	if is_instance_valid(_teaching_waits_row):
		for child in _teaching_waits_row.get_children():
			_teaching_waits_row.remove_child(child)
			child.queue_free()
		var waits: Array = detail.get("wait_tiles", [])
		if _teaching_advice.visible and not waits.is_empty():
			var shanten_val: int = int(detail.get("shanten", 1))
			var tag := UI.label("听" if shanten_val == 0 else "进张", 12, UI.MUTED)
			tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			_teaching_waits_row.add_child(tag)
			for i in mini(4, waits.size()):
				var entry = waits[i]
				if not (entry is Dictionary):
					continue
				var wt: String = str(entry.get("tile", ""))
				var rem: int = int(entry.get("remaining", 0))
				var wtex := TileArt.face(wt)
				if wtex == null:
					continue
				var cell := HBoxContainer.new()
				cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
				cell.add_theme_constant_override("separation", 2)
				var mini_card := PanelContainer.new()
				mini_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
				mini_card.custom_minimum_size = Vector2(20, 28)
				mini_card.add_theme_stylebox_override("panel", UI.card(Color("#f4ecd8"), 3, 1, Color("#cfbd99"), 1))
				var icon := TextureRect.new()
				icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
				icon.texture = wtex
				icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				mini_card.add_child(icon)
				cell.add_child(mini_card)
				var r_lbl := UI.label("剩%d" % rem, 11, Color("#89f0bd") if rem >= 3 else (Color("#f0c977") if rem > 0 else Color("#f18c78")))
				r_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
				r_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				cell.add_child(r_lbl)
				_teaching_waits_row.add_child(cell)
		_teaching_waits_row.visible = _teaching_advice.visible and _teaching_waits_row.get_child_count() > 0
	if is_instance_valid(_teaching_risk_label):
		var meta_lines := PackedStringArray()
		var risk_text: String = str(detail.get("risk_text", ""))
		if not risk_text.is_empty():
			meta_lines.append("风险：" + risk_text)
		if not opponent_notes.is_empty():
			meta_lines.append("对手：" + str(opponent_notes[0]))
		_teaching_risk_label.text = "\n".join(meta_lines)
		_teaching_risk_label.visible = _teaching_advice.visible and not meta_lines.is_empty()
	for button in _buttons.get_children():
		button.recommended = button.action == action and (button.tile_id < 0 or button.tile_id == tile_id)
	if _teaching_advice.visible:
		_teaching_advice.size = Vector2(248.0, 0.0)
		_teaching_advice.reset_size()
		_queue_hud_layout()
		_clear_teaching_advice.call_deferred()


func _find_tile_value(tile_id: int) -> String:
	if tile_id < 0 or _round_projection.is_empty():
		return ""
	for player in _round_projection.get("players", []):
		for face in player.get("hand", []):
			if int(face.get("id", -1)) == tile_id:
				return str(face.get("value", ""))
	var last_d: Dictionary = _round_projection.get("last_discard", {})
	if int(last_d.get("tile_id", -1)) == tile_id:
		return str(last_d.get("tile", ""))
	var ch: Dictionary = _round_projection.get("choices", {})
	if int(ch.get("tile_id", -1)) == tile_id:
		return str(ch.get("value", ""))
	return ""


func _receive_teaching(result: Dictionary) -> void:
	if not is_instance_valid(_teaching_status) or not _tile_action.is_empty():
		return
	if not _teaching_enabled or _screen != "play" or result.is_empty():
		_set_teaching_advice("")
		if is_instance_valid(_table):
			_table.set_hint_tile(-1)
		return
	if _view.is_empty() or result.room_instance_id != _view.room.room_instance_id or int(result.round_number) != int(_view.room.round_number) or int(result.prompt_id) != int(_round_projection.get("prompt_id", -1)):
		if is_instance_valid(_table):
			_table.set_hint_tile(-1)
		return
	var rec_action := str(result.get("action", ""))
	var rec_id := int(result.get("tile_id", -1))
	var sentence := str(result.message).trim_suffix("。").split("，", true, 1)
	var detail: Dictionary = result.get("advice_detail", {})
	var opp_notes: Array = result.get("opponent_notes", [])
	var status_line: String = str(detail.get("status_text", ""))
	var display_text: String = sentence[0] + "。"
	if not status_line.is_empty():
		display_text += "\n" + status_line
	else:
		var reasons = result.get("reasons", [])
		var reason := str(reasons[0]) if not reasons.is_empty() else (sentence[1] if sentence.size() > 1 else "")
		if not reason.is_empty():
			display_text += "\n" + reason.replace("\n", " ").trim_suffix("。") + "。"
	_set_teaching_advice(display_text, rec_action, rec_id, detail, opp_notes)
	if is_instance_valid(_table):
		var playable: bool = rec_id >= 0 and rec_action in ["discard", "ready", "concealed_kong", "add_kong"] and _choices().get(rec_action + "_ids", []).has(rec_id)
		_table.set_hint_tile(rec_id if playable else -1)

func _refresh_smart_assist() -> void:
	if _screen != "play" or _round_projection.is_empty() or _view.is_empty():
		if is_instance_valid(_ting_overlay):
			_ting_overlay.clear_all()
		if is_instance_valid(_table):
			_table.set_match_highlight("")
		return
	var enabled: bool = _settings.profile().smart_hints
	var viewer := int(_view.get("seat", -1))
	var selected_id := int(_order.view().selected_id)
	if not _choices().get("discard_ids", []).has(selected_id): selected_id = -1
	if is_instance_valid(_ting_overlay):
		var badge_anchor := Rect2()
		if _identities.size() > 0 and is_instance_valid(_identities[0]):
			var r := _identities[0].get_global_rect()
			badge_anchor = Rect2(r.position - _ting_overlay.global_position, r.size)
		var lifted_pt := Vector2(-1.0, -1.0)
		if selected_id >= 0 and is_instance_valid(_table) and _table.tiles.has(selected_id):
			var node: MeshInstance3D = _table.tiles[selected_id]
			var lifted_pose: Transform3D = _table.global_transform * _table._destinations.get(selected_id, node.transform)
			var top_y := INF
			var sum_x := 0.0
			for c in 8:
				var pt := _table_screen_point(lifted_pose * node.get_aabb().get_endpoint(c))
				top_y = minf(top_y, pt.y)
				sum_x += pt.x
			lifted_pt = Vector2(sum_x / 8.0, top_y) - _ting_overlay.global_position
		_ting_overlay.sync_state(_round_projection, viewer, selected_id, enabled, badge_anchor, lifted_pt)
	var match_value := ""
	if enabled and selected_id >= 0 and viewer >= 0 and viewer < _round_projection.get("players", []).size():
		for face in _round_projection.players[viewer].get("hand", []):
			if int(face.get("id", -1)) == selected_id:
				match_value = str(face.get("value", ""))
				break
	if is_instance_valid(_table):
		_table.set_match_highlight(match_value)


func _show_table_notice() -> void:
	var phase: String = _round_projection.get("phase", "")
	if _tile_action != "":
		_table_message.text = "请选择要%s的牌" % ACTION_NAMES[_tile_action]
	elif phase == "dice":
		_table_message.text = "正在掷骰"
	elif phase == "dealt":
		_table_message.text = "正在发牌"
	elif _clock.get("phase") == "grace":
		_table_message.text = "额外出牌时间"
	else:
		_table_message.text = _layout_warning


func _layout_conflict(_seat: int, _group: String) -> void:
	_layout_warning = "当前布局没有安全位置，已保留原牌位置"
	_show_table_notice()


func _refresh_actions() -> void:
	if is_instance_valid(_clock_face): _clock_face.apply_quality(_table.quality)
	var choices := _choices()
	var responding: bool = _round_projection.get("phase") == "response"
	var response_value := str(choices.get("value", "")) if responding else ""
	var key := choices.duplicate(true)
	key["auto_play"] = _auto_play_active()
	key["own_hand_moving"] = _own_turn_hand_moving()
	key["response_value"] = response_value
	if key == _action_key:
		for button in _buttons.get_children():
			if button.has_method("apply_quality"): button.apply_quality(_table.quality)
		return
	_action_key = key
	var disabled: bool = key.auto_play or key.own_hand_moving
	var actions: Array = choices.get("actions", [])
	_response_tile_face.texture = TileArt.face(response_value) if not response_value.is_empty() else null
	_response_preview.visible = _response_tile_face.texture != null and not key.auto_play
	_table.set_response_highlight(response_value if not key.auto_play and (actions.has("pong") or actions.has("kong")) else "")
	for button in _buttons.get_children():
		_buttons.remove_child(button)
		button.queue_free()
	for action in ACTION_ORDER:
		if not actions.has(action):continue
		if action in ["concealed_kong", "add_kong"]:
			var ids: Array = choices.get(action + "_ids", [])
			for face in _round_projection.players[int(_view.seat)].hand:
				if not ids.has(face.id):
					continue
				var button := TableActionButton.new();button.configure(action,ACTION_NAMES[action], _pick_kong.bind(action, int(face.id), int(choices.prompt_id)))
				button.tile_id = int(face.id)
				button.recommended = action == _recommended_action and button.tile_id == _recommended_tile
				button.apply_quality(_table.quality)
				button.icon = TileArt.face(face.value)
				button.add_theme_constant_override("icon_max_width", 24)
				button.accessibility_name = "%s%s" % [SettlementView.tile_name(face.value), button.text]
				button.tooltip_text = button.accessibility_name
				button.disabled = disabled
				_buttons.add_child(button)
		elif ACTION_NAMES.has(action):
			var button := TableActionButton.new();button.configure(action,ACTION_NAMES[action], _pick_action.bind(action))
			button.recommended = action == _recommended_action
			button.apply_quality(_table.quality)
			button.disabled = disabled
			_buttons.add_child(button)
	_buttons.visible = not key.auto_play and _buttons.get_child_count() > 0
	if not _buttons.visible:
		return
	const MotionConfig = preload("res://src/presentation/MotionConfig.gd")
	for index_from_right in _buttons.get_child_count():
		var button := _buttons.get_child(-1 - index_from_right) as TableActionButton
		button.start_entrance(index_from_right * float(MotionConfig.value("action_button", "enter_stagger")))
	_fit_action_buttons()

func _fit_action_buttons(queue_layout: bool = true) -> void:
	if not is_instance_valid(_buttons) or not _page_key.is_empty(): return
	var buttons := _buttons.get_children()
	if buttons.is_empty(): return
	var response: bool = (_round_projection.get("phase") == "response" or buttons.any(func(button): return button.action == "self_win")) \
		and buttons.all(func(button): return HudLayout.RESPONSE_BUTTON_SIZES.has(button.action))
	var scale_factor := UI.scale_factor(_ui_scale_level)
	var sep := 10 if buttons.size() <= 4 else 8
	var diameter := HudLayout.OWN_ACTION_SIZE
	if not response:
		var area := capture_hud_item("actions")
		var width: float = float(area.width) * _safe.size.x
		var height: float = float(area.height) * _safe.size.y
		var slots := maxi(4, buttons.size())
		var wanted: float = float(area.button_scale) * HudLayout.OWN_ACTION_SIZE * _safe.size.y / 692.0
		diameter = clampf(minf(wanted, minf(height, (width - (slots - 1) * sep) / slots)), 52.0, 120.0)
		_buttons.add_theme_constant_override("separation", sep)
	var extent := Vector2.ZERO
	var button_height := 0.0
	var right: TableActionButton
	for index in range(buttons.size() - 1, -1, -1):
		var button: TableActionButton = buttons[index]
		var side: float = HudLayout.RESPONSE_BUTTON_SIZES[button.action] * scale_factor if response else diameter
		if button.action in ["concealed_kong", "add_kong"]:
			side = HudLayout.OWN_ACTION_SIZE
		button.custom_minimum_size = Vector2.ONE * side
		button.size = button.custom_minimum_size
		if right != null:
			# Keep the response pass hit area distinct when it borders another action.
			extent.x += (28.0 if right.action == "pass" else 12.0) * scale_factor if response else sep
		extent.x += button.size.x
		button.position.x = -extent.x
		button_height = maxf(button_height, button.size.y)
		var above := -button.face_card_rect().position.y + 3.0 if button.icon else 0.0
		extent.y = maxf(extent.y, button.size.y + above)
		right = button
	for button: Control in buttons:
		button.position = Vector2(button.position.x + extent.x, extent.y - button.size.y)
	_response_preview.size = Vector2(54, 72) * scale_factor
	_response_preview.position = Vector2(-_response_preview.size.x - HudLayout.ACTION_PREVIEW_GAP,
		extent.y - (button_height + _response_preview.size.y) * 0.5)
	_buttons.offset_right = -8
	_buttons.offset_left = -8 - extent.x
	_buttons.offset_bottom = -_safe.size.y * 0.14
	_buttons.offset_top = _buttons.offset_bottom - extent.y
	if queue_layout: _queue_hud_layout()


func _hud_items() -> Dictionary:
	if not _page_key.is_empty():return _editable_items()
	var items:Dictionary=_table.custom_profile.data.get("hud",{}).duplicate(true) if _table.custom_profile else {}
	if not items.has("actions"):items.actions=_default_action_row()
	if items.has("advice") and not items.advice.get("visible", true): items.erase("advice")
	for key in HIDDEN_HUD:
		if not items.has(key):items[key]=HudLayout.capture(_hud_controls[key],_safe)
		if not items[key].has("visible"):items[key].visible=false
	return items

func _editable_items() -> Dictionary:
	if not _table.custom_profile:return {}
	var data:Dictionary=_table.custom_profile.data
	if _page_key.is_empty():
		if not data.has("hud"):data.hud={}
		return data.hud
	if not data.has("pages"):data.pages={}
	if not data.pages.has(_page_key):data.pages[_page_key]={}
	return data.pages[_page_key]

func set_hud_item(key:String,row:Dictionary) -> void:
	_editable_items()[key]=row

func clear_hud_item(key:String) -> void:
	_editable_items().erase(key)
func _default_action_row() -> Dictionary:
	var width:=minf(600,_safe.size.x-16)
	return {"x":1-(8+width*0.5)/_safe.size.x,"y":1-(_safe.size.y*0.14+32)/_safe.size.y,"scale":1.0,"width":width/_safe.size.x,"height":64/_safe.size.y}
func capture_hud_item(key: String) -> Dictionary:
	var controls:=editable_hud_controls()
	if not _page_key.is_empty():return _hud_items().get(key,PageLayout.capture(controls[key],_safe)).duplicate(true)
	var row:Dictionary=_hud_items().get(key,HudLayout.capture(controls[key],_safe)).duplicate()
	if key=="actions":
		var fallback:=_default_action_row()
		row.width=row.get("width",fallback.width);row.height=row.get("height",fallback.height)
		row.button_scale = row.get("button_scale", 692.0 / _safe.size.y)
	else:
		row.width=maxf(1,controls[key].size.x)/_safe.size.x
		row.height=maxf(1,controls[key].size.y)/_safe.size.y
	return row
func hud_item_rect(key: String) -> Rect2:
	return HudLayout.item_rect(key,_hud_items(),editable_hud_controls(),_safe)

func resize_hud_item(key: String, rect: Rect2) -> void:
	var row:=capture_hud_item(key)
	if key=="settlement":row.scale=1.0
	var factor:float=row.scale
	var minimum:=Vector2(328,48)*factor if key=="actions" else Vector2(16,16)
	rect.size=rect.size.clamp(minimum,_safe.size.min(_safe.size*factor))
	var offset:=PageLayout.scroll_offset(editable_hud_controls()[key]) if not _page_key.is_empty() else Vector2.ZERO
	var center:Vector2=((rect.get_center()-_safe.global_position+offset)/_safe.size).clamp(Vector2.ZERO,Vector2.ONE*(16 if not _page_key.is_empty() else 1))
	row.x=center.x;row.y=center.y
	row.width=rect.size.x/(_safe.size.x*factor);row.height=rect.size.y/(_safe.size.y*factor)
	set_hud_item(key,row)
	_apply_hud_layout()

func editable_hud_controls() -> Dictionary:
	if not _page_key.is_empty():return _page_controls
	var result := _hud_controls.duplicate()
	if is_instance_valid(_win_feedback):
		result["win/portrait"] = _win_feedback._portrait
		result["win/title"] = _win_feedback._title
		result["win/names"] = _win_feedback._names
	if _screen == "settlement" and _frame.get_child_count() == 1:
		result.settlement = _frame.get_child(0)
		for index in _settlement_names.badges.size(): result["player/" + str(index)] = _settlement_names.badges[index]
		if is_instance_valid(_next_round_button) and _next_round_button.get_parent() == _safe:
			result.next_round = _next_round_button
	var occurrences := {}
	for button in _buttons.get_children():
		var action: String = button.action
		var count: int = occurrences.get(action, 0)
		occurrences[action] = count + 1
		result["action/" + action + "/" + str(count)] = button
	return result

func _queue_hud_layout() -> void:
	if _hud_layout_queued or not is_instance_valid(_hud): return
	_hud_layout_queued = true
	_apply_hud_layout.call_deferred()

func _apply_hud_layout() -> void:
	_hud_layout_queued = false
	if not is_instance_valid(_table) or not _table.custom_profile: return
	if not _page_key.is_empty():
		PageLayout.apply({} if is_instance_valid(_profile_setup) and _profile_setup.typing else _hud_items(),_page_controls,_safe)
		return
	# The old desktop split result pane has its own name layout, unlike the full-screen phone table.
	if _screen=="settlement" and not table_play_only:return
	_fit_action_buttons(false)
	HudLayout.apply(_hud_items(), editable_hud_controls(), _safe)
	if _screen == "play":
		_clear_action_strip()
		_clear_teaching_advice()
		if _mode == "tutorial":
			_tutorial_overlay.fit_guide(_identities[2].get_global_rect().position.x)
		_refresh_smart_assist()
	if is_instance_valid(_telemetry_bar) and _telemetry_bar.visible:
		_telemetry_bar.refresh_now()
	if _screen=="settlement" and table_play_only:
		_constrain_settlement()
		_clear_settlement_side_names()
		_position_next_round()

func _clear_teaching_advice() -> void:
	if not is_instance_valid(_teaching_advice) or not _teaching_advice.is_visible_in_tree():
		return
	if _identities.size() <= 3 or not is_instance_valid(_identities[3]):
		return
	var scale_xy: Vector2 = _teaching_advice.get_parent().get_global_transform_with_canvas().get_scale()
	var adv_rect := _teaching_advice.get_global_rect()
	var min_global: Vector2 = _teaching_advice.get_combined_minimum_size() * scale_xy
	adv_rect.size = adv_rect.size.max(min_global)
	var left_badge := _identities[3].get_global_rect()
	if adv_rect.grow(8.0).intersects(left_badge):
		var safe := _safe.get_global_rect()
		var fit_above_y: float = left_badge.position.y - adv_rect.size.y - 10.0
		if fit_above_y >= safe.position.y + 56.0:
			_teaching_advice.offset_transform_position.y += (fit_above_y - adv_rect.position.y) / maxf(0.01, scale_xy.y)
		else:
			var target_x: float = minf(left_badge.end.x + 12.0, safe.end.x - adv_rect.size.x - 12.0)
			var target_y: float = safe.position.y + 62.0
			_teaching_advice.offset_transform_position.x += (target_x - adv_rect.position.x) / maxf(0.01, scale_xy.x)
			_teaching_advice.offset_transform_position.y += (target_y - adv_rect.position.y) / maxf(0.01, scale_xy.y)


func _clear_action_strip() -> void:
	if not _buttons.is_visible_in_tree() or _buttons.get_child_count() == 0: return
	var anchors := _action_hand_anchors()
	if anchors.is_empty(): return
	var strip := _action_strip_bounds()
	var shift: Vector2 = Vector2(anchors.right, anchors.bottom) - strip.end
	shift.y += _action_public_clearance(Rect2(strip.position + shift, strip.size))
	var safe := _safe.get_global_rect()
	if safe.has_area():
		var target_pos := strip.position + shift
		var max_x := maxf(safe.position.x, safe.end.x - strip.size.x)
		var max_y := maxf(safe.position.y, safe.end.y - strip.size.y)
		target_pos.x = clampf(target_pos.x, safe.position.x, max_x)
		target_pos.y = clampf(target_pos.y, safe.position.y, max_y)
		shift = target_pos - strip.position
	_buttons.offset_transform_position += shift / _hud.get_global_transform().get_scale()


func _action_hand_anchors() -> Dictionary:
	var viewer: int = _table.viewer
	var right_seat := Seats.next(viewer)
	var hand_top := INF
	var rack_right := -INF
	var thirteenth_right := -INF
	var right_hand_left := INF
	for key in _table.tiles:
		var tile: MeshInstance3D = _table.tiles[key]
		if tile.get_meta("zone", "") != "hand": continue
		var seat: int = tile.get_meta("seat", -1)
		if seat != viewer and seat != right_seat: continue
		var pose: Transform3D = _table._destinations.get(key, tile.transform)
		var bounds := _project_action_tile(tile, pose)
		if seat == viewer:
			hand_top = minf(hand_top, bounds.position.y)
			rack_right = maxf(rack_right, bounds.end.x)
			if tile.get_meta("hand_index", -1) == 12:
				thirteenth_right = bounds.end.x
		else:
			right_hand_left = minf(right_hand_left, bounds.position.x)
	if hand_top == INF: return {}
	var gap := HudLayout.ACTION_TILE_GAP
	var facing := TableView.Layout.facing(viewer)
	var edge: float = _table.table_edge()
	var felt_limit := minf(_table_screen_point(facing * Vector3(edge, 0, -edge)).x,
		_table_screen_point(facing * Vector3(edge, 0, edge)).x) - 4.0
	var own_edge := thirteenth_right if thirteenth_right != -INF else rack_right
	var right := own_edge
	if right_hand_left != INF:
		right = right_hand_left - gap
		# Preserve the standing-hand clearance when the two projections don't line up.
		if thirteenth_right != -INF:
			right = clampf(thirteenth_right, right_hand_left - 14.0, right_hand_left - 10.0)
	return {"right": minf(right, felt_limit), "bottom": hand_top - gap,
		"right_hand_left": right_hand_left, "thirteenth_right": thirteenth_right, "hand_top": hand_top}


func _project_action_tile(tile: MeshInstance3D, local_pose: Transform3D) -> Rect2:
	var pose: Transform3D = _table.global_transform * local_pose
	var box := tile.get_aabb()
	var bounds := Rect2(_table_screen_point(pose * box.position), Vector2.ZERO)
	for corner in range(1, 8):
		bounds = bounds.expand(_table_screen_point(pose * box.get_endpoint(corner)))
	return bounds


func _action_public_clearance(strip: Rect2) -> float:
	var compact := size.is_equal_approx(Vector2(1280.0, 720.0))
	var obstacles: Array[Rect2] = []
	for key in _table.tiles:
		var tile: MeshInstance3D = _table.tiles[key]
		if tile.get_meta("seat", -1) != _table.viewer: continue
		var zone: String = tile.get_meta("zone", "")
		if zone == "chicken" or (compact and zone in ["meld", "discard"]):
			obstacles.append(_project_action_tile(tile, _table._destinations.get(key, tile.transform)))
	# Wide screens keep the fixed bottom unless the strip really covers an exposed chicken.
	if not compact and not obstacles.any(func(rect): return strip.intersects(rect)):
		return 0.0
	var top := strip.position.y
	var moved := true
	while moved:
		var next_top := strip.position.y
		for bounds in obstacles:
			var obstacle := bounds.grow(1.0)
			if strip.intersects(obstacle):
				next_top = minf(next_top, obstacle.position.y - strip.size.y - 0.01)
		moved = next_top < strip.position.y
		strip.position.y = next_top
	return strip.position.y - top


func _action_strip_bounds() -> Rect2:
	var bounds := _buttons.get_global_rect()
	for piece: Control in _buttons.get_children() + [_response_preview]:
		if piece.is_visible_in_tree():
			bounds = bounds.merge(_action_piece_bounds(piece))
	return bounds


func _action_piece_bounds(piece: Control) -> Rect2:
	var bounds := piece.get_global_rect()
	if piece is TableActionButton and piece.icon:
		bounds = bounds.merge(piece.get_global_transform() * piece.face_card_rect().grow(3.0))
	return bounds


func _update_restore_button() -> void:
	if not is_instance_valid(_restore_button): return
	var in_play_hand: bool = str(_round_projection.get("phase", "")) not in ["", "dice", "settled"]
	_restore_button.visible = in_play_hand and (_order.view().manual or not _order.view().pending_insert_ids.is_empty())
	_restore_button.disabled = _waiting_for_foreground() or _auto_play_active() or not _table.own_hand_stable() or is_instance_valid(_leave_overlay)
	_sort_button.disabled = _restore_button.disabled or _sort_busy or _sort_wait_ack or _round_projection.get("phase", "") in ["", "dice", "dealt", "settled"]

func _restore_hand_order() -> void:
	if _screen != "play" or _waiting_for_foreground() or _auto_play_active() or not _table.own_hand_stable() or is_instance_valid(_leave_overlay): return
	_cancel_sort()
	_order.restore_order()
	_restore_scope = _sort_scope()
	if is_instance_valid(_ting_overlay):
		_ting_overlay.show_toast("已恢复默认牌序", 1.4)
	_play_cue("tile_slide", 0.92)
	_apply_order()
	_update_restore_button()
	_queue_hud_layout()

func _sort_scope() -> Dictionary:
	if _view.is_empty() or _round_projection.get("players",[]).size()!=4: return {}
	var profile := _settings.profile()
	var safe := HandSort.safe_view(_round_projection,profile.suit_order,profile.hand_priority)
	return {"room_instance_id":_view.room.room_instance_id,"round_number":int(_view.room.get("round_number",1)),
		"seat":int(_view.seat),"prompt_id":int(_round_projection.prompt_id),"signature":var_to_bytes(safe).hex_encode()}
func _cancel_sort() -> void:
	if is_instance_valid(_sorter): _sorter.cancel()
	_sort_plans.clear(); _sort_index=-1; _sort_scope_cache={}; _sort_busy=false
	if is_instance_valid(_sort_status): _sort_status.text=""; _sort_status.hide()
func _sort_hand() -> void:
	if _screen!="play" or _waiting_for_foreground() or _auto_play_active() or not _table.own_hand_stable() or is_instance_valid(_leave_overlay) or _sort_busy or _sort_wait_ack: return
	if _choices().get("actions",[]).has("self_win"):
		_sort_wait_ack = true
		_sort_decline_prompt = int(_round_projection.prompt_id)
		_sort_decline_ready = _round_projection.players[int(_view.seat)].ready
		if not _client.submit(int(_round_projection.prompt_id),"sort"):
			_sort_wait_ack = false
		_update_restore_button()
		return
	if _sort_scope_cache == _sort_scope() and not _sort_plans.is_empty(): _cycle_sort(); return
	_start_sort()
func _start_sort() -> void:
	var scope := _sort_scope()
	if scope.is_empty(): return
	_sort_busy=true; _sort_scope_cache=scope
	_sort_status.text="正在整理排法…"
	_sort_status.show()
	var profile := _settings.profile()
	if not _sorter.request(scope,_round_projection,profile.suit_order,profile.hand_priority): _cancel_sort()
	_update_restore_button()
func _sort_completed(result: Dictionary) -> void:
	if result.scope != _sort_scope_cache: return
	if result.scope != _sort_scope() or _screen!="play": _cancel_sort(); return
	_sort_busy=false; _sort_plans=result.plans; _sort_index=-1
	if _sort_plans.is_empty(): _sort_status.text="当前没有可用的排法"
	else: _cycle_sort()
	_update_restore_button()
func _cycle_sort() -> void:
	_sort_index=posmod(_sort_index+1,_sort_plans.size())
	var plan: Dictionary=_sort_plans[_sort_index]
	var before: Dictionary = _order.view()
	if not _order.apply_sort_plan(plan.slots,plan.merge_draw): return
	if plan.merge_draw and not before.get("draw_merged",false):
		_insert_plan = HandArrangement._insertion_plan(plan.slots,{"tile_id":before.draw_id,"discard_id":-1,"before_slots":before.slots})
		# Explicit sort has no discard event, but still needs a one-shot space-then-insert animation.
		_insert_plan.discard_id = -2 - int(_round_projection.prompt_id)
	_restore_scope={}
	_sort_status.text="排法 %d/%d：%s"%[_sort_index+1,_sort_plans.size(),plan.message]
	_sort_status.tooltip_text=plan.structure
	_sort_status.show()
	if is_instance_valid(_ting_overlay):
		_ting_overlay.show_toast("智能排法 %d/%d · %s" % [_sort_index + 1, _sort_plans.size(), plan.message], 2.0)
	_play_cue("tile_slide")
	_apply_order()

func _trigger_action_fx(prev_round: Dictionary, next_round: Dictionary) -> void:
	if not is_instance_valid(_fx_stage) or _transition.active:
		return
	var prev_players: Array = prev_round.get("players", [])
	var next_players: Array = next_round.get("players", [])
	if prev_players.size() != 4 or next_players.size() != 4:
		return
	var viewer := int(_view.get("seat", 1))
	for seat in 4:
		var rel := Seats.relative(viewer, seat)
		var old_p: Dictionary = prev_players[seat]
		var new_p: Dictionary = next_players[seat]
		if not bool(old_p.get("ready", false)) and bool(new_p.get("ready", false)):
			_fx_stage.play_action("ready", rel)
		var old_melds: Array = old_p.get("melds", [])
		var new_melds: Array = new_p.get("melds", [])
		if new_melds.size() > old_melds.size():
			var added: Dictionary = new_melds.back()
			var tile_label := SettlementView.tile_name(str(added.get("tile", "")))
			if added.get("kind") == "pung":
				_fx_stage.play_action("pong", rel, tile_label)
				_table.pulse_table_shake(0.10)
			elif added.get("kind") == "kong":
				var is_concealed := bool(added.get("concealed", false))
				_fx_stage.play_action("concealed_kong" if is_concealed else "kong", rel, "" if is_concealed else tile_label)
				_table.pulse_table_shake(0.15)
		else:
			for idx in mini(old_melds.size(), new_melds.size()):
				if old_melds[idx].get("kind") == "pung" and new_melds[idx].get("kind") == "add_kong":
					var tile_label := SettlementView.tile_name(str(new_melds[idx].get("tile", "")))
					_fx_stage.play_action("add_kong", rel, tile_label)
					_table.pulse_table_shake(0.14)
		# 本家新摸牌轻脆手感音效
		if seat == viewer and int(new_p.get("draw_id", -1)) >= 0 and int(new_p.get("draw_id", -1)) != int(old_p.get("draw_id", -1)):
			if prev_round.get("phase", "") not in ["", "dice", "dealt"]:
				_play_cue("tile_draw")
	# 冲锋鸡检测（幺鸡 / 八筒首次打出）
	var old_charges: Dictionary = prev_round.get("charge_chickens", {})
	var new_charges: Dictionary = next_round.get("charge_chickens", {})
	for chicken_tile in ["tiao1", "tong8"]:
		if not old_charges.has(chicken_tile) and new_charges.has(chicken_tile):
			var owner := int(new_charges[chicken_tile].get("owner", -1))
			if owner in range(4):
				var label := "幺鸡" if chicken_tile == "tiao1" else "八筒"
				_fx_stage.play_action("charge_chicken", Seats.relative(viewer, owner), label)
				_table.pulse_table_shake(0.16)
				_play_cue("charge_chicken")

func _play_cue(clip: String, pitch: float = 1.0) -> void:
	if is_instance_valid(_sound):
		_sound.play_cue(clip, pitch)

func _start_flip_reveal(key: String, result: Dictionary) -> void:
	TableSettlementFlow.start_flip_reveal(self, key, result)


func _cancel_flip_reveal() -> void:
	TableSettlementFlow.cancel_flip_reveal(self)


func _flip_reveal_finished(key: String) -> void:
	TableSettlementFlow.flip_reveal_finished(self, key)


func _cancel_chicken_reveal() -> void:
	TableSettlementFlow.cancel_chicken_reveal(self)

func _extract_win_badges(result: Dictionary, settlement: Dictionary) -> PackedStringArray:
	return TableSettlementFlow.extract_win_badges(result, settlement)

func _start_chicken_reveal(settlement: Dictionary) -> void:
	TableSettlementFlow.start_chicken_reveal(self, settlement)

func _show_win_feedback(result: Dictionary, key: String) -> void:
	TableSettlementFlow.show_win_feedback(self, result, key)


func _own_turn_hand_moving() -> bool:
	return _round_projection.get("phase") == "turn" and _round_projection.turn == _view.get("seat") and not _table.own_hand_stable()


func _update_hand_actions() -> void:
	if _screen == "play":
		_refresh_actions()
		_update_restore_button()


func _pick_kong(action: String, tile_id: int, prompt: int) -> void:
	var choices := _choices()
	if choices.get("prompt_id", -1) == prompt and choices.get(action + "_ids", []).has(tile_id):
		_submit_action(action, tile_id)


func _pick_action(action: String) -> void:
	if _screen != "play" or _auto_play_active() or is_instance_valid(_leave_overlay) or _own_turn_hand_moving():
		return
	var choices := _choices()
	if not choices.get("actions", []).has(action):
		return
	if action in ["discard", "ready"]:
		if _tile_action == action:
			_clear_tile_action(true)
			return
		var ids: Array = choices.get(action + "_ids", [])
		var selected := int(_order.view().selected_id)
		if ids.has(selected):
			_submit_action(action, selected)
		else:
			_tile_action = action
			_show_table_notice()
			if is_instance_valid(_table):
				_table.set_hint_tiles(ids)
			if is_instance_valid(_ting_overlay):
				var hint := "请点击亮起的牌或上滑打出并报听（点空白或再点报听取消）" if action == "ready" else "请点击要出打的牌（点空白取消）"
				_ting_overlay.show_toast(hint, 3.0)
	else:
		_submit_action(action, int(choices.get("tile_id", -1)))


func _choices() -> Dictionary:
	return {} if _waiting_for_foreground() or _transition.active else _round_projection.get("choices", {})


func _clear_tile_action(show_cancel_toast: bool = false) -> void:
	if _tile_action.is_empty():
		return
	_tile_action = ""
	_show_table_notice()
	if is_instance_valid(_table):
		_table.set_hint_tile(-1)
	if _mode == "tutorial":
		_apply_tutorial_hint()
	if show_cancel_toast and is_instance_valid(_ting_overlay):
		_ting_overlay.show_toast("已取消操作")


func _submit_action(action: String, tile_id: int, confirmed_swipe: bool = false) -> void:
	var choices := _choices()
	if _screen != "play" or is_instance_valid(_leave_overlay) or _auto_play_active() or not choices.get("actions", []).has(action):
		return
	if _own_turn_hand_moving() and not (action in ["discard", "ready"] and confirmed_swipe):
		return
	if _mode == "tutorial" and is_instance_valid(_tutorial_session):
		if not _tutorial_session.submit_player(int(choices.prompt_id), action, tile_id):
			return
	else:
		var review_snapshot := _view.duplicate(true) if AiPlayer.has_pro_policy() or AiPlayer.has_master_policy() else {}
		if not _client.submit(int(choices.prompt_id), action, tile_id):
			_table_message.text = "该操作暂不可用"
			return
		if not review_snapshot.is_empty():
			_coach_tracker.record_submission(review_snapshot, action, tile_id)
	_vibrate(ACTION_HAPTICS_MS.get(action, 0))
	if is_instance_valid(_table):
		_table.set_hint_tile(-1)
	if action in ["discard", "ready"]:
		_ting_overlay.hide_selected_tile()
	if _tile_action.is_empty():
		_show_table_notice()
	else:
		_clear_tile_action()


func _cancel_table_selection() -> void:
	if _screen != "play" or is_instance_valid(_leave_overlay) or _waiting_for_foreground():
		return
	_clear_tile_action(true)
	if _order.view().selected_id >= 0:
		_order.clear_selection()
		_apply_order()


func _tile_clicked(tile_id: int) -> void:
	if _screen != "play" or is_instance_valid(_leave_overlay) or _auto_play_active() or _waiting_for_foreground() or not _table.can_play_hand():
		return
	if _tile_action != "":
		if _choices().get(_tile_action + "_ids", []).has(tile_id):
			_submit_action(_tile_action, tile_id)
		elif is_instance_valid(_ting_overlay):
			_ting_overlay.show_toast("该牌不能%s，请点击或上滑亮起绿光的牌" % ACTION_NAMES[_tile_action], 2.0)
		return
	if not _choices().get("discard_ids", []).has(tile_id):
		return
	var ready_to_discard := tile_id if _table._hold_tap_confirms else _order.tap(tile_id)
	_apply_order()
	if _choices().get("discard_ids", []).has(ready_to_discard):
		_submit_action("discard", ready_to_discard)
	else:
		_play_cue("tile_select")
		if _order.view().selected_id == tile_id:
			_vibrate(10)

func _blocked_discard_clicked(tile_id: int) -> void:
	if _screen != "play" or is_instance_valid(_leave_overlay) or _auto_play_active() or _waiting_for_foreground(): return
	var own: Dictionary = _round_projection.players[int(_view.seat)]
	var melds: Array = own.melds
	var tile: MeshInstance3D = _table.tiles[tile_id]
	var reason := "这张牌本回合不能打出"
	if own.ready:
		reason = "已报听，本回合不能手动出牌"
	elif own.draw_id < 0 and not melds.is_empty() and melds.back().kind == "pung" and melds.back().tile == tile.get_meta("value"):
		reason = "碰牌后，本回合不能打出同值牌"
	_ting_overlay.show_toast(reason)


func _swipe_discard(tile_id: int) -> void:
	if _screen != "play" or is_instance_valid(_leave_overlay) or _auto_play_active() or _waiting_for_foreground():
		return
	if _tile_action != "":
		if _choices().get(_tile_action + "_ids", []).has(tile_id):
			_submit_action(_tile_action, tile_id, true)
		elif is_instance_valid(_ting_overlay):
			_ting_overlay.show_toast("该牌不能%s，请点击或上滑亮起绿光的牌" % ACTION_NAMES[_tile_action], 2.0)
		return
	if _choices().get("discard_ids", []).has(tile_id):
		_submit_action("discard", tile_id, true)


func _on_discard_drag_state_changed(active: bool, ready_to_release: bool) -> void:
	if is_instance_valid(_ting_overlay) and _ting_overlay.has_method("set_discard_drag_hint"):
		_ting_overlay.call("set_discard_drag_hint", _screen == "play" and active, _screen == "play" and ready_to_release)


func _drag_started(tile_id: int) -> void:
	if _screen == "play" and not _waiting_for_foreground() and not is_instance_valid(_leave_overlay) and _order.begin_drag(tile_id):
		_cancel_sort()
		_drag_position = []
		_published_motion_at = -50
		_last_drag_sound_slot = -1
		if is_instance_valid(_table) and _table.tiles.has(tile_id):
			_last_drag_sound_slot = int(_table.tiles[tile_id].get_meta("hand_index", -1))
		_last_drag_sound_ms = Time.get_ticks_msec()
		_play_cue("tile_select", 0.96)
		_apply_order()


func _drag_slot_changed(slot: int) -> void:
	if _waiting_for_foreground(): return
	_order.move_gap(slot)
	var now := Time.get_ticks_msec()
	if slot != _last_drag_sound_slot and now - _last_drag_sound_ms >= 140:
		_last_drag_sound_slot = slot
		_last_drag_sound_ms = now
		_play_cue("tile_slide", 1.0)
	_apply_order()


func _drag_finished(slot: int) -> void:
	if _waiting_for_foreground(): return
	_order.commit_drag(slot)
	_drag_position = []
	_last_drag_sound_slot = -1
	_play_cue("tile_select", 0.90)
	_apply_order()


func _drag_moved(position: Array) -> void:
	if _screen != "play" or int(_order.view().dragged_id) < 0:
		return
	var now := Time.get_ticks_msec()
	if now - _published_motion_at < 50:
		return
	_published_motion_at = now
	_drag_position = position.duplicate()
	_publish_display()


func _apply_order() -> void:
	if is_instance_valid(_table):
		_table.set_hand_order(_take_display_order())
		_publish_display()
		_update_restore_button()
		_refresh_smart_assist()
		_queue_hud_layout()


func _take_display_order() -> Dictionary:
	var display := _order.view()
	if not _insert_plan.is_empty():
		display.insertion = _insert_plan
		_insert_plan = {}
	return display


func _publish_display() -> void:
	if _mode in ["solo", "tutorial"] or _view.is_empty() or _waiting_for_foreground() or int(_round_projection.get("prompt_id", -1)) < 0 or _round_projection.get("phase") == "settled":
		return
	var order := _order.view()
	var public_order := {"slots": order.slots, "pending_insert_ids": order.pending_insert_ids,
		"dragged_id": order.dragged_id, "selected_id": order.selected_id, "manual": order.manual,"draw_merged":order.draw_merged}
	if int(order.dragged_id) >= 0 and not _drag_position.is_empty():
		public_order.drag_position = _drag_position.duplicate()
	var key := [_view.room.room_instance_id, _view.room.round_number, _round_projection.prompt_id, public_order]
	if key == _published_display:
		return
	_published_display = key
	if not _client.set_hand_display(public_order):
		_published_display = []


func _center_wall(seat: int) -> void:
	if _screen == "play":
		_client.center_wall(seat)


func _cue_key(cue: Dictionary) -> String:
	return "%s/%d/%d" % [cue.room_instance_id, int(cue.round_number), int(cue.prompt_id)]


func _presentation_required(cue: Dictionary) -> void:
	if not is_instance_valid(_table) or _view.is_empty():
		return
	var key := _cue_key(cue)
	if _completed_presentation.has(key):
		_client.finish_presentation.call_deferred(cue)
	else:
		_shown_cues["%s/%d" % [key, int(cue.seat)]] = cue.duplicate()


func _presentation_finished(prompt_id: int) -> void:
	if _view.is_empty() or int(_round_projection.get("prompt_id", -1)) != prompt_id:
		return
	if _mode == "tutorial":
		if is_instance_valid(_tutorial_session):
			_tutorial_session.notify_ready_draw_animation_done(prompt_id)
		return
	var room: Dictionary = _view.room
	var key := _cue_key({"room_instance_id": room.room_instance_id, "round_number": room.round_number, "prompt_id": prompt_id})
	_completed_presentation.clear()
	_completed_presentation[key] = true
	for identifier in _shown_cues.keys():
		var cue: Dictionary = _shown_cues[identifier]
		_shown_cues.erase(identifier)
		if _cue_key(cue) == key:
			_client.finish_presentation.call_deferred(cue)


func _build_settlement() -> void:
	MainLobbyBuilder.build_settlement(self)

func _toggle_settlement_peek() -> void:
	TableSettlementFlow.toggle_settlement_peek(self)


func _settlement_viewer() -> int:
	return TableSettlementFlow.settlement_viewer(self)


func _refresh_settlement_names() -> void:
	TableSettlementFlow.refresh_settlement_names(self)


func _settlement_review_callback() -> Callable:
	if _view.is_empty() or _view.get("room", {}).is_empty() or _view.get("settlement", {}).is_empty():
		return Callable()
	var key := "%s/%d" % [str(_view.room.get("room_instance_id", "")), int(_view.settlement.get("round_number", 0))]
	if _round_review_cache_key != key:
		_round_review_cache_key = key
		_round_review_mistakes = _coach_tracker.analyze_round() if AiPlayer.has_pro_policy() or AiPlayer.has_master_policy() else []
	return _open_round_review if not _round_review_mistakes.is_empty() else Callable()


func _open_round_review() -> void:
	_close_round_review()
	if _round_review_mistakes.is_empty():
		return
	_round_review_panel = RoundReviewPanel.new()
	_round_review_panel.theme = MainLobbyBuilder.menu_theme(_ui_scale_level)
	_safe.add_child(_round_review_panel)
	_round_review_panel.show_mistakes(_round_review_mistakes, _close_round_review)
	if _ui_scale_level != 0:
		UI.apply_control_scale(_round_review_panel, UI.scale_factor(_ui_scale_level))
	_round_review_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	var zoom := UI.scale_factor(_ui_scale_level)
	var w := clampf(_safe.size.x * 0.72 * zoom, 560.0, minf(_safe.size.x * 0.84, _safe.size.x - 40.0))
	var h := clampf(_safe.size.y * 0.76 * zoom, 340.0, minf(_safe.size.y * 0.84, _safe.size.y - 36.0))
	_round_review_panel.custom_minimum_size = Vector2(w, h)
	_round_review_panel.size = Vector2(w, h)
	_round_review_panel.offset_left = -w * 0.5
	_round_review_panel.offset_right = w * 0.5
	_round_review_panel.offset_top = -h * 0.5
	_round_review_panel.offset_bottom = h * 0.5


func _close_round_review() -> void:
	if is_instance_valid(_round_review_panel):
		if _round_review_panel.get_parent():
			_round_review_panel.get_parent().remove_child(_round_review_panel)
		_round_review_panel.queue_free()
	_round_review_panel = null


func _refresh_settlement_ready() -> void:
	TableSettlementFlow.refresh_settlement_ready(self)


func _record_controls() -> HBoxContainer:
	var row := HBoxContainer.new()
	_record_button = UI.button("提交本局记录", _request_record)
	_record_status = UI.label("", 16, UI.MUTED)
	_record_status.set_meta("page_label","记录提交提示")
	_record_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_record_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(_record_button)
	row.add_child(_record_status)
	_record_changed(_view.get("record_submission", {}))
	return row


func _request_record() -> void:
	_record_status.text = "正在请求提交…"
	if not _client.request_record_submission():
		_record_status.text = "当前无法请求提交。"


func _record_changed(state: Dictionary) -> void:
	if not is_instance_valid(_record_button):
		return
	var status: String = state.get("status", "")
	_record_button.disabled = status in ["queued", "sending", "stored"]
	_record_button.text = "重试提交" if status == "failed" else "提交本局记录"
	_record_status.text = state.get("message", "")


func _fit_settlement() -> void:
	TableSettlementFlow.fit_settlement(self)

func _retire_next_round() -> void:
	TableSettlementFlow.retire_next_round(self)

func _position_next_round() -> void:
	TableSettlementFlow.position_next_round(self)

func _clear_settlement_side_names() -> void:
	TableSettlementFlow.clear_settlement_side_names(self)

func _table_screen_point(point: Vector3) -> Vector2:
	return _table.camera.unproject_position(point)*_board.size/Vector2(_board_world.size).max(Vector2.ONE)+_board.global_position

func _settlement_geometry() -> Dictionary:
	return TableSettlementFlow.settlement_geometry(self)

func _constrain_settlement() -> void:
	TableSettlementFlow.constrain_settlement(self)


func _prepare_next_round() -> void:
	TableSettlementFlow.prepare_next_round(self)


func _back_home(destination: String = "home") -> void:
	if _leaving: return
	_clear_tile_action()
	_on_discard_drag_state_changed(false, false)
	var was_seated := not _view.is_empty()
	var was_closed := _table_recovery == TableRecovery.CLOSED
	_table_recovery = TableRecovery.NONE
	_stop_room_recovery()
	_leaving = true
	if not _view.is_empty() and not _application_paused and not was_closed:
		_begin_table_transition(false)
	if is_instance_valid(_client):
		await _client.leave()
	if _transition.active: await _transition.finished
	_leaving = false
	_frame.show()
	_table.apply_view({})
	_view.clear()
	_round_projection.clear()
	_published_display = []
	_drag_position = []
	_restore_display_next = false
	_action_key = {"reset": true}
	_shown_cues.clear()
	_completed_presentation.clear()
	_result_seen = ""
	_cancel_flip_reveal()
	_live_ticket.clear()
	_set_status("")
	if was_seated and destination=="home":
		if _mode in ["solo", "tutorial"]: _mode="online"
		destination="connect"
	elif _mode == "tutorial":
		_mode = "online"
	_sync_room_settings()
	_show(destination)


func _restore_recent_room() -> void:
	OnlineSessionFlow.restore_recent_room(self)


func _verify_recent_room() -> void:
	OnlineSessionFlow.verify_recent_room(self)


func _recover_online_endpoint(room: Dictionary) -> void:
	OnlineSessionFlow.recover_online_endpoint(self, room)


func _connect_recovery(ticket: Dictionary, address: String, port: int) -> bool:
	return OnlineSessionFlow.connect_recovery(self, ticket, address, port)


func _recovery_timeout() -> void:
	OnlineSessionFlow.recovery_timeout(self)


func _recovery_failed(reason: String) -> void:
	OnlineSessionFlow.recovery_failed(self, reason)


func _stop_room_recovery(suspend: bool = false) -> void:
	OnlineSessionFlow.stop_room_recovery(self, suspend)


func _remember_ticket(ticket: Dictionary) -> void:
	OnlineSessionFlow.remember_ticket(self, ticket)


func _retry_table() -> void:
	OnlineSessionFlow.retry_table(self)


func _session_ended(reason: String) -> void:
	OnlineSessionFlow.session_ended(self, reason)


func _start_tutorial_stage(stage_id: String, sync_step: bool = false) -> bool:
	var spec := TutorialStages.get_stage(stage_id)
	if spec.is_empty():
		return false
	_stop_tutorial()
	if is_instance_valid(_client):
		_client._reset()
		_client.mode = "solo"
	_stop_room_recovery()
	_table_recovery = TableRecovery.NONE
	_restoring = false
	_mode = "tutorial"
	_tutorial_stage_id = stage_id
	_tutorial_hint_ids.clear()
	_result_seen = ""
	_view.clear()
	_round_projection.clear()
	_tutorial_session = TutorialSession.new()
	if sync_step:
		_tutorial_session.step_delay_s = 0.0
	add_child(_tutorial_session)
	_tutorial_session.view_changed.connect(_view_changed)
	_tutorial_session.step_changed.connect(_on_tutorial_step)
	_tutorial_session.guidance_toast.connect(_on_tutorial_toast)
	_tutorial_session.stage_cleared.connect(_on_tutorial_cleared)
	if is_instance_valid(_tutorial_overlay):
		_tutorial_overlay.begin_stage(spec)
	if not _tutorial_session.start(spec, _profile()):
		_stop_tutorial()
		return false
	_start_seating()
	return true


func _replay_tutorial_stage() -> void:
	if not _tutorial_stage_id.is_empty():
		_start_tutorial_stage(_tutorial_stage_id)


func _exit_tutorial_to_map() -> void:
	_stop_tutorial()
	_tutorial_stage_id = ""
	await _back_home("tutorial")


func _stop_tutorial() -> void:
	_tutorial_hint_ids.clear()
	if is_instance_valid(_tutorial_overlay):
		_tutorial_overlay.hide()
	if is_instance_valid(_tutorial_session):
		_tutorial_session.stop()
		_tutorial_session.queue_free()
	_tutorial_session = null


func _on_tutorial_step(info: Dictionary) -> void:
	if _mode != "tutorial":
		return
	if is_instance_valid(_tutorial_overlay):
		_tutorial_overlay.apply_step(info)
	_tutorial_hint_ids.clear()
	if bool(info.get("waiting_player", false)):
		for hid in info.get("hint_ids", []):
			_tutorial_hint_ids.append(int(hid))
	_apply_tutorial_hint()


func _apply_tutorial_hint() -> void:
	if _mode != "tutorial" or not is_instance_valid(_table):
		return
	if not _tile_action.is_empty():
		return
	if _tutorial_hint_ids.size() == 1:
		_table.set_hint_tile(int(_tutorial_hint_ids[0]))
	elif _tutorial_hint_ids.size() > 1:
		_table.set_hint_tiles(_tutorial_hint_ids)
	else:
		_table.set_hint_tile(-1)


func _on_tutorial_toast(message: String) -> void:
	if _mode == "tutorial" and is_instance_valid(_ting_overlay) and not message.is_empty():
		_ting_overlay.show_toast(message, 2.4)


func _on_tutorial_cleared(summary: Dictionary) -> void:
	if _mode != "tutorial":
		return
	if bool(summary.get("passed", false)) and _tutorial_progress != null:
		_tutorial_progress.mark_completed(str(summary.get("stage_id", "")))
	if is_instance_valid(_tutorial_overlay):
		_tutorial_overlay.show_cleared(summary, _view.settlement)

