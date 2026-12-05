extends SceneTree
const Main = preload("res://scenes/Main.tscn")
const Result = preload("res://src/app/SettlementView.gd")
const Profile = preload("res://src/presentation/TableLayoutProfile.gd")
const Dice = preload("res://src/runtime/DiceRoll.gd")
const Settings = preload("res://src/app/AppSettings.gd")
const Round = preload("res://src/domain/Round.gd")
const Catalog = preload("res://src/domain/TileCatalog.gd")
const Wall = preload("res://src/domain/Wall.gd")
const Scoring = preload("res://src/anshun/scoring/ScoringEngine.gd")
const Retire = preload("res://tests/AudioRetirement.gd")
var checks := 0
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, note: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL clarity: " + note)

func settle() -> void:
	for i in 10:
		await process_frame

func _make_finish(app, viewer: int, white: int, carry: int) -> void:
	var probe := Wall.new(Catalog.values(697))
	probe.open(viewer, 4)
	var cards := ["wan1","wan2","wan3","wan4","wan5","wan6","wan7","wan8","wan9","tiao1","tiao2","tiao3","tong5"]
	var fixed := {}
	for index in cards.size():
		var offset: int = 48 if index == 12 else (index / 4) * 16 + index % 4
		fixed[(probe.break_index + offset) % 108] = cards[index]
	fixed[(probe.break_index + 52) % 108] = "tong5"
	var pool: Array = Catalog.values(285)
	for value in fixed.values():
		pool.erase(value)
	var stock := []
	for index in 108:
		stock.append(fixed[index] if fixed.has(index) else pool.pop_back())
	var round_state := Round.new()
	round_state.start(viewer, 4, white, stock, carry)
	round_state.begin_dealer_turn()
	round_state.submit(viewer, round_state.prompt_id, "self_win", -1)
	var snap: Dictionary = round_state.snapshot_for(viewer)
	var facts: Dictionary = round_state.settlement_facts()
	var ledger: Dictionary = Scoring.settle(facts)
	var members := []
	for seat in 4:
		members.append({"nickname": ["东秀", "牌友小明", "麻将搭子", "清风"][seat], "score": 200 + int(ledger.deltas[seat]), "ai_id": seat, "connected": true, "player_id": "p-" + str(seat), "avatar": seat + 1})
	app._round_projection = snap
	app._view = {"seat": viewer, "room": {"room_instance_id": "clarity", "round_number": 1, "seats": members, "mode": "solo"}, "round": snap,
		"settlement": {"round_number": 1, "next_dealer_seat": viewer, "viewer_seat": viewer,
			"scores": members.map(func(m): return m.score), "seats": members,
			"players": facts.players, "round_meta": facts.round_meta, "last_discard": facts.last_discard, "ledger": ledger}}
	app._mode = "solo"
	app._table.viewer = viewer
	app._table.apply_view(snap)
	app._show("settlement")
	await settle()
	app._queue_hud_layout()
	await settle()

func _check_both_ready_discard() -> void:
	var waiting := ["wan1","wan2","wan3","wan4","wan5","wan6","tong2","tong3","tong4","tiao6","tiao7","tiao8","wan9"]
	var players := []
	for seat in 4:
		players.append({"ready":seat in [0,1],"concealed":waiting.duplicate(),"melds":[],"discards":[]})
	players[1].concealed = ["wan1","wan2","wan3","wan4","wan5","wan6","wan7","wan8","wan9","tiao2","tiao3","tiao4","tiao5","tiao5"]
	var ledger := Scoring.settle({"players":players,"last_discard":{},"round_meta":{"winners":[1],"discard_seat":0,"win_tile":"tiao5"}})
	var panel := Result.new()
	panel._table_overlay = true
	var flow := HFlowContainer.new()
	panel.add_child(flow)
	for item in Result.display_items(ledger.items[1]):
		panel._add_item(flow, item, 1)
	var captions := flow.find_children("*", "Label", true, false).map(func(node): return node.text)
	check(captions == ["报听胡+24","杀报+20"], "both ready: panel shows two independent charges")
	check(ledger.pairwise[1] == [44.0,0.0,0.0,0.0], "both ready: only the discarder pays the winner 44")
	panel.free()

func run() -> void:
	var entries := []
	for i in 3:
		entries.append({"kind":"flip","label":"翻鸡","tiles":["wan"+str(i+1)],"tile_ids":[i],"amount":1,"opponents":[0,2,3]})
	entries.append({"kind":"bonus","label":"自摸基础分","tiles":[],"tile_ids":[],"amount":4,"opponents":[0,2,3]})
	var original := JSON.stringify(entries)
	var grouped := Result.display_items(entries)
	check(JSON.stringify(entries) == original, "grouping never rewrites the ledger")
	check(grouped.size() == 2 and grouped[0].tiles == ["wan1","wan2","wan3"] and grouped[0].tile_ids == [0,1,2] and grouped[0].amount == 3, "three flip tiles share one +3 caption")
	var other: Dictionary = entries[0].duplicate(true); other.opponents = [2]; entries.append(other)
	other = entries[0].duplicate(true); other.amount = -1; entries.append(other)
	check(Result.display_items(entries).size() == 4, "different payers and opposite signs are never combined")
	var chicken := {"kind":"chicken","label":"普通鸡","source":"hand","tiles":["tiao1","tiao1","tiao1"],"tile_ids":[10,11,12],"amount":6,"opponents":[0,2,3]}
	var charge := {"kind":"charge","label":"冲锋鸡","source":"discard","tiles":["tiao1"],"tile_ids":[20],"amount":4,"opponents":[0,2,3]}
	for example in [
		["抢杠胡基础分", 12, "抢杠胡+12"], ["点炮基础分（叫牌）", 17, "杠放炮+17"],
		["点炮基础分（未叫牌）", 21, "杠放炮+21"], ["报听胡牌", 20, "报听胡+20"],
		["杀报", 24, "杀报+24"], ["大干扣", 24, "大干+24"], ["干扣", 14, "干扣+14"],
		["海底", 5, "海底捞+5"], ["大对子单吊", 24, "大单吊+24"],
	]:
		var item := {"kind":"win","label":example[0],"amount":example[1],"opponents":[0]}
		check(Result.item_caption(item, 1) == example[2] + "\n计分：下家", "short settlement name and original score for " + example[0])
	check(Result.item_caption({"kind":"penalty","label":"荒牌基础补付","amount":4}, 1) == "荒牌+4", "ordinary draw payment uses the short name")
	check(Result.item_caption({"kind":"penalty","label":"荒牌牌型分","pattern_label":"小七对","amount":24}, 1) == "荒牌小七对+24", "a draw with a scoring pattern keeps its name")
	check(Result.outcome_text({"ledger":{"winners":[]}}, 1) == "流局", "draw title still reads 流局")
	check(Result.item_caption(chicken, 1) == "普通鸡×3 +6" and Result.item_caption(charge, 1) == "冲锋鸡+4", "three ordinary chickens and the charge chicken retain distinct details and counts")
	for owner in 4:
		for provider in 4:
			if provider == owner: continue
			var kong := {"kind":"kong_base","label":"明杠","kong_kind":"exposed","from_seat":provider,"tiles":["tiao1","tiao1","tiao1","tiao1"],"amount":4,"opponents":[provider]}
			var position: String = ["你","下家","对家","上家"][posmod(owner-provider,4)]
			check(Result.item_caption(kong, owner).get_slice("\n",0) == "明杠（%s）+4" % position, "exposed kong details retain the provider relative to the row's owner")
			var other_kong: Dictionary = kong.duplicate(true)
			other_kong.from_seat = posmod(provider+1,4)
			check(Result.display_items([kong,other_kong]).size() == 2, "different kong providers are never merged")
	var other_chicken: Dictionary = chicken.duplicate(true)
	other_chicken.tiles = ["tong8"];other_chicken.tile_ids = [13];other_chicken.amount = 2;other_chicken.source = "discard"
	var mixed := Result.display_items([chicken,other_chicken])
	check(mixed.size() == 1 and mixed[0].tiles == ["tiao1","tiao1","tiao1","tong8"] and mixed[0].amount == 8, "ordinary one-bamboo and eight-dots share one group across their physical locations")
	for label in ["冲锋鸡","冲锋金鸡"]:
		var first := charge.duplicate(true);first.label = label;first.amount = 8 if label == "冲锋金鸡" else 4
		var second := first.duplicate(true);second.tiles = ["tong8"];second.tile_ids = [21]
		mixed = Result.display_items([first,second,chicken])
		check(mixed.size() == 2 and mixed[0].tiles == ["tiao1","tong8"] and mixed[0].amount == first.amount*2, "both charge faces combine only within the same chicken category")
	var gold := charge.duplicate(true);gold.label = "冲锋金鸡";gold.amount = 8
	check(Result.display_items([charge,gold,chicken]).size() == 3, "ordinary, charge and golden charge remain separate categories")
	var preview := Result.new()
	preview._table_overlay = true
	var flow := HFlowContainer.new()
	preview.add_child(flow)
	for item in [charge, chicken]: preview._add_item(flow, item, 1)
	check(flow.get_child(0).get_child(1).text == "+4" and flow.get_child(1).get_child(1).text == "+6" and flow.get_child(1).get_child(0).get_child_count() == 3, "same-kind tiles stay together with only their own group score visible")
	for owner in 4:
		for provider in 4:
			if provider == owner: continue
			var icons := preview._item_faces({"kind":"kong_base","kong_kind":"exposed","from_seat":provider,"tiles":["wan6","wan6","wan6","wan6"]}, owner)
			var relative := posmod(owner-provider, 4)
			if relative == 2:
				check(icons is VBoxContainer and icons.get_child(0).get_child(0).get_meta("sideways") and icons.get_child(1).get_child_count() == 3, "opposite provider uses a cross tile above the three owned tiles")
			else:
				check(icons.get_child_count() == 4 and icons.get_child(0 if relative == 3 else 3).get_meta("sideways"), "side provider is indicated at the correct end of the exposed kong")
			icons.free()
	var pattern := {"kind":"pattern","label":"小七对","tiles":["wan4"],"amount":24,"opponents":[0,2,3]}
	preview._add_item(flow,pattern,1)
	check(flow.get_child(2).find_children("*","TextureRect",true,false).is_empty() and flow.get_child(2).find_children("*","Label",true,false).any(func(node):return node.text == "小七对+24"), "whole-hand patterns show text and score without an arbitrary winning face")
	var ticket_win := {"kind":"win","label":"通行证胡牌","tiles":["wan4"],"amount":4,"opponents":[0]}
	preview._add_item(flow,ticket_win,1)
	check(flow.get_child(3).find_children("*","TextureRect",true,false).is_empty() and flow.get_child(3).find_children("*","Label",true,false).any(func(node):return node.text == "胡牌+4"), "permission-based win is captioned as 胡牌 and has no tile image")
	for owner in 4:
		for provider in 4:
			if owner == provider: continue
			preview._add_item(flow,{"kind":"kong_base","label":"明杠","kong_kind":"exposed","from_seat":provider,"tiles":["wan6","wan6","wan6","wan6"],"amount":4,"opponents":[provider]},owner)
			var last := flow.get_child(flow.get_child_count()-1)
			check(last.get_child(1).text == "+4", "all twelve exposed-kong combinations show only the face group and score, without a source caption")
	for overlay in [false,true]:
		preview._table_overlay = overlay
		for kong_kind in ["concealed","add_kong","exposed"]:
			for amount in [4,-4]:
				var item := {"kind":"kong_base","label":"暗杠" if kong_kind == "concealed" else "加杠","kong_kind":kong_kind,"from_seat":0,"tiles":["wan6","wan6","wan6","wan6"],"amount":amount,"opponents":[0,2,3]}
				preview._add_item(flow,item,1)
				var group := flow.get_child(flow.get_child_count()-1)
				check(group.get_child_count() == 2 and group.get_child(0).find_children("*","TextureRect",true,false).size() == 4 and group.get_child(1).text == Result.delta_text(amount), "tile-based kong entries show only their complete faces and score in both layouts")
		preview._add_item(flow,{"kind":"chicken","label":"普通鸡","tiles":[],"amount":2,"opponents":[0,2,3]},1)
		var fallback := flow.get_child(flow.get_child_count()-1)
		check(fallback.get_child_count() == 1 and fallback.get_child(0).text == "普通鸡+2", "entries with no face show their name and score instead of an empty picture group")
	preview.free()
	_check_both_ready_discard()
	var payments := {"pairwise":[[0,-27,4,6],[27,0,31,33],[-4,-31,0,2],[-6,-33,-2,0]],"deltas":[-17,91,-33,-41],"multiplier":1}
	var expected_payments := [[-27,4,6],[31,33,27],[2,-4,-31],[-6,-33,-2]]
	for owner in 4:
		var actual := Result.relative_payments(payments,owner)
		check(actual == expected_payments[owner] and actual.reduce(func(a,b):return a+b,0) == payments.deltas[owner], "the real recorded game maps each player's own upper/opposite/lower payments and reconciles with its net")
	payments.multiplier = 2
	payments.pairwise[1] = [54,0,62,66]
	check(Result.relative_payments(payments,1) == [62,66,54], "display reads the final pairwise ledger without applying the round multiplier again")
	for viewer in 4:
		for winner in 4:
			for source in 4:
				var position: String = ["你","下家","对家","上家"][posmod(viewer-winner,4)]
				var provider: String = ["你","下家","对家","上家"][posmod(viewer-source,4)]
				for ready in [false,true]:
					var result := {"ledger":{"winners":[winner]},"round_meta":{"self_draw":true,"discard_seat":source},"players":[{},{},{},{}]}
					result.players[winner].ready = ready
					var announced := "（报听）" if ready else ""
					check(Result.outcome_text(result,viewer) == position+announced+"自摸", "self draw is relative to the viewer and only actual reporting is marked")
					result.round_meta.self_draw = false
					check(Result.outcome_text(result,viewer) == position+announced+"胡（"+provider+"）", "discard win identifies both winner and provider relative to the viewer")

	var viewport := SubViewport.new()
	viewport.size = Vector2i(1602, 720)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var cfg := "user://clarity-test-%d.cfg" % Time.get_ticks_usec()
	var app = Main.instantiate()
	var win_items := [
		{"kind":"bonus","label":"自摸基础分","amount":4}, {"kind":"pattern","label":"平胡","amount":4},
		{"kind":"win","label":"点炮基础分（叫牌）","amount":17}, {"kind":"win","label":"点炮基础分（未叫牌）","amount":21},
		{"kind":"win","label":"抢杠胡基础分","amount":12},
	]
	check(app._extract_win_badges({"winners":[0]}, {"ledger":{"items":[win_items]}}) == PackedStringArray(["杠放炮","抢杠胡"]), "win badges share the settlement names and avoid duplicates")
	app.table_play_only = true
	app._settings = Settings.new(cfg)
	app._settings.save_profile("清晰验证", 1)
	viewport.add_child(app)
	await settle()
	check(not app._clock_face._caption.visible, "countdown text stays hidden while numerical timer remains")
	for viewer in [1, 0, 3, 2]:
		var rs := Round.new()
		rs.start(viewer, 4, 2, Catalog.values(541))
		rs.begin_dealer_turn()
		app._table.apply_view(rs.snapshot_for(viewer))
		await settle()
		check(app._table._badges.is_empty(), "dealer and ready markers are shown beside player names rather than as 3D table badges")
		for white in [2, 4]:
			await _make_finish(app, viewer, white, 2)
			var panel = app._frame.get_child(0)
			var heading = panel._headings[0]
			var reason = heading.get_child(0)
			check(heading.get_child(1).text == "你自摸", "middle heading shows round outcome")
			var expected_flip: String = str(app._view.get("settlement", {}).get("round_meta", {}).get("flip_tile", ""))
			if expected_flip.is_empty():
				check(heading.get_child(2).get_child(0).text == "未翻鸡", "upper-right explicitly reports no flip")
			else:
				check(heading.get_child(2).get_child_count() == 1, "upper-right shows the compact flip chicken badge")
			if white == 4:
				var pair = reason.get_child(0)
				check(pair.values == [4, 4] and pair.dice.size() == 2, "double dice take priority")
				for idx in 2:
					check((pair.dice[idx].basis * Dice.FACE_NORMALS[3]).dot(Vector3.UP) > 0.999, "opening dice mesh matches value")
			else:
				check(reason.get_child(0).text == "上局流局", "carry-only round shows previous draw reason")
			var rect: Rect2 = panel.get_global_rect()
			check(panel._headings[1].get_child(2).get_children().map(func(node):return node.text) == ["上","对","下","合计"], "the header shows three payment columns and the total")
			for index in 4:
				var owner: int = [viewer,posmod(viewer+1,4),posmod(viewer+2,4),posmod(viewer-1,4)][index]
				var matrix: Array = app._view.settlement.ledger.pairwise
				var expected := [posmod(owner+1,4),posmod(owner+2,4),posmod(owner-1,4)].map(func(other_seat):return Result.delta_text(int(matrix[owner][other_seat])))
				expected.append(Result.delta_text(int(app._view.settlement.ledger.deltas[owner])))
				check(panel._rows_info[index].score.get_children().map(func(node):return node.text) == expected, "each rendered row uses its own position rather than the viewer's position for the three payments")
			check(app._settlement_area.grow(1).encloses(rect) and app._safe.get_global_rect().grow(1).encloses(rect), "settlement stays in fixed centered area inside safe bounds (viewer=%d white=%d area=%s rect=%s)" % [viewer, white, app._settlement_area, rect])
			var labels: Array = panel.find_children("*", "Label", true, false).map(func(n): return n.text)
			check(labels.has("自摸+4") and not labels.has("自摸基础分+4"), "self draw uses short +4 label")
			var opposite := posmod(viewer + 2, 4)
			for node in app._table.tiles.values():
				if node.get_meta("zone", "") != "hand" or node.get_meta("seat", -1) != opposite:
					continue
				check(is_equal_approx(node.basis.get_scale().x, 1.24), "opposite ended-round hand uses enlarged settlement size")
				var normal: Vector3 = node.basis.y.normalized()
				var toward_camera: Vector3 = (app._table.camera.position - node.position).normalized()
				check(absf(normal.dot(Vector3.UP) - cos(deg_to_rad(20.0))) < 0.001 and normal.dot(toward_camera) > Vector3.UP.dot(toward_camera), "opposite revealed hand tilts 20 deg toward camera")
				var bounds := Rect2()
				for corner in 8:
					var pt: Vector2 = app._table_screen_point(node.global_transform * node.get_aabb().get_endpoint(corner))
					bounds = Rect2(pt, Vector2.ZERO) if corner == 0 else bounds.expand(pt)
				check(not rect.intersects(bounds), "settlement panel does not cover opposite hand")
	await Retire.release_app(app, self)
	viewport.free()
	DirAccess.remove_absolute(cfg)
	print("UI clarity: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
