extends SceneTree

const Main = preload("res://scenes/Main.tscn")
const Settings = preload("res://src/app/AppSettings.gd")
const RuleEngine = preload("res://src/anshun/scoring/RuleEngine.gd")
const TutorialStages = preload("res://src/tutorial/TutorialStages.gd")
const TutorialProgress = preload("res://src/tutorial/TutorialProgress.gd")
const TutorialSession = preload("res://src/tutorial/TutorialSession.gd")
const AudioRetirement = preload("res://tests/AudioRetirement.gd")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, msg: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("FAIL tutorial: " + msg)


func _run() -> void:
	_test_stage_catalog_and_examples()
	await _test_all_stages_end_to_end()
	await _test_progress_and_main_ui()
	print("Tutorial: %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _test_stage_catalog_and_examples() -> void:
	check(TutorialStages.ALL_STAGES.size() == 17, "exactly 17 tutorial stages exist")
	var seen_ids := {}
	for spec in TutorialStages.ALL_STAGES:
		var sid := str(spec.id)
		check(not sid.is_empty() and not seen_ids.has(sid), "unique stage id: " + sid)
		seen_ids[sid] = true
		var examples: Array = spec.get("examples", [])
		var min_ex := 3 if str(spec.chapter) == "patterns" else 2
		check(examples.size() >= min_ex, "%s has >= %d combinations" % [sid, min_ex])
		var expected_pat: String = str(spec.get("verify", {}).get("expected_pattern", ""))
		for ex in examples:
			var combined: Array = ex.hand.duplicate()
			combined.append(ex.win_tile)
			var analyzed := RuleEngine.analyze(combined, ex.melds, str(ex.win_tile))
			check(bool(analyzed.get("win", false)), "%s example wins: %s" % [sid, str(ex.label)])
			if not expected_pat.is_empty():
				var special := RuleEngine.special_pattern_key(analyzed)
				var matched: bool = (special == expected_pat) or (special.is_empty() and bool(analyzed.get(expected_pat, false)))
				check(matched, "%s example matches pattern %s (%s)" % [sid, expected_pat, str(ex.label)])


func _test_all_stages_end_to_end() -> void:
	for spec in TutorialStages.ALL_STAGES:
		var sid := str(spec.id)
		var session := TutorialSession.new()
		session.step_delay_s = 0.0
		root.add_child(session)
		var cleared_list: Array = []
		var toasts: Array = []
		session.stage_cleared.connect(func(summary): cleared_list.append(summary))
		session.guidance_toast.connect(func(msg): toasts.append(msg))
		check(session.start(spec, {"nickname": "测试新手", "avatar": 1}), "stage starts cleanly: " + sid)

		# Negative guard test on op_ready: discarding tiao9 without ready is rejected gracefully
		if sid == "op_ready":
			var ch0 := session._round.choices(0)
			var tiao9_id := -1
			for id in ch0.get("discard_ids", []):
				if session._round.wall.value(int(id)) == "tiao9":
					tiao9_id = int(id)
					break
			check(tiao9_id >= 0, "op_ready has tiao9 discard id")
			var bad_ok := session.submit_player(int(ch0.prompt_id), "discard", tiao9_id)
			check(not bad_ok and not toasts.is_empty(), "op_ready rejects plain discard when ready is required")

		var steps: Array = spec.player_steps
		for si in steps.size():
			var legal := session._round.choices(0)
			check(not legal.is_empty(), "%s step %d has player choices" % [sid, si + 1])
			if legal.is_empty():
				break
			var st: Dictionary = steps[si]
			var act: String = str(st.allowed_actions[0])
			var allowed_tiles: Array = st.get("allowed_tiles", [])
			var target_val: String = str(allowed_tiles[0]) if not allowed_tiles.is_empty() else ""
			var tid := session._find_tile_id(0, legal, act, target_val)
			var ok := session.submit_player(int(legal.prompt_id), act, tid)
			check(ok, "%s step %d (%s/%s) submits cleanly" % [sid, si + 1, act, target_val])
			if not ok:
				break

		check(cleared_list.size() == 1, "%s emits stage_cleared once" % sid)
		if cleared_list.size() == 1:
			var sum: Dictionary = cleared_list[0]
			check(bool(sum.get("passed", false)), "%s passes all verification flags/patterns" % sid)
		session.stop()
		session.queue_free()


func _test_progress_and_main_ui() -> void:
	var folder := "user://tutorial-ui-" + str(Time.get_ticks_usec())
	check(DirAccess.make_dir_absolute(folder) == OK, "create temp user folder")
	var cfg_path := folder.path_join("profile.cfg")
	var prog_path := folder.path_join("dongxiu-tutorial-v1.cfg")

	# Persistence check
	var p1 := TutorialProgress.new(prog_path)
	check(not p1.is_completed("op_discard"), "fresh progress starts incomplete")
	check(p1.mark_completed("op_discard"), "mark_completed writes cleanly")
	var p2 := TutorialProgress.new(prog_path)
	check(p2.is_completed("op_discard"), "TutorialProgress persists across reloads")

	# Full Main UI smoke: Lobby -> 教学 -> 第5关(报听上滑) -> 完成 -> 回大厅看打勾与重进
	var app = Main.instantiate()
	app._settings = Settings.new(cfg_path)
	check(app._settings.save_profile("学徒甲", 1), "save profile")
	root.add_child(app)
	await process_frame

	var tut_btn: Button = app._lobby_tutorial_button
	check(is_instance_valid(tut_btn), "lobby shows 教学 button")
	tut_btn.pressed.emit()
	await process_frame
	check(app._screen == "tutorial" and is_instance_valid(app._tutorial_panel), "clicking 教学 opens tutorial level map")
	check(app._tutorial_panel._stage_buttons.size() == 17, "tutorial map renders all 17 stage cards")

	# Start Stage 5 (op_ready) in synchronous step mode for deterministic UI verification
	check(app._start_tutorial_stage("op_ready", true), "launch op_ready directly on Main table")
	var deadline := Time.get_ticks_msec() + 5000
	while (app._transition.active or app._choices().is_empty()) and Time.get_ticks_msec() < deadline:
		await process_frame
		OS.delay_msec(5)
	check(app._screen == "play" and app._mode == "tutorial", "tutorial enters live play screen")
	check(is_instance_valid(app._tutorial_overlay) and app._tutorial_overlay.visible, "tutorial overlay is visible on table")

	# Test ready + swipe-up discard via Main._pick_action("ready") + Main._swipe_discard(tiao9_id)
	var ready_ids: Array = app._choices().get("ready_ids", [])
	check(not ready_ids.is_empty(), "op_ready has legal ready_ids on Main")
	if not ready_ids.is_empty():
		var target_id := int(ready_ids[0])
		app._pick_action("ready")
		check(app._tile_action == "ready", "clicking 报听 enters ready tile-selection mode")
		app._swipe_discard(target_id)
		await process_frame
		check(app._tile_action.is_empty(), "swipe_discard during ready submits ready and clears _tile_action")

	# Now op_ready auto-draws winning wan8; wait for hand travel animation to settle, then trigger self_win
	var deadline2 := Time.get_ticks_msec() + 5000
	while app._own_turn_hand_moving() and Time.get_ticks_msec() < deadline2:
		await process_frame
		OS.delay_msec(5)
	var actions: Array = app._choices().get("actions", [])
	check(actions.has("self_win"), "op_ready advances to self_win after ready swipe discard")
	if actions.has("self_win"):
		app._submit_action("self_win", -1)
		await process_frame
	check(app._tutorial_progress.is_completed("op_ready"), "clearing op_ready marks checkmark in TutorialProgress")

	# Exit back to map and verify repeatable entry + checkmark persistence
	await app._exit_tutorial_to_map()
	await process_frame
	check(app._screen == "tutorial", "exiting tutorial returns to tutorial stage map")
	var op_ready_btn: Button = app._tutorial_panel._stage_buttons.get("op_ready")
	check(is_instance_valid(op_ready_btn) and op_ready_btn.text.contains("✓"), "cleared stage shows ✓ checkmark button")
	check(app._start_tutorial_stage("op_ready", true), "cleared stage can be entered repeatedly")
	await app._exit_tutorial_to_map()

	await AudioRetirement.release_app(app, self)
	if FileAccess.file_exists(cfg_path):
		DirAccess.remove_absolute(cfg_path)
	if FileAccess.file_exists(prog_path):
		DirAccess.remove_absolute(prog_path)
	DirAccess.remove_absolute(folder)
