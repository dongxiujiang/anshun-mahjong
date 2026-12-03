extends RefCounted
## 新手教学 17 大关卡剧本库：7 关基础与核心操作 + 10 关安顺捉鸡全胡牌牌型（每关均含多种真实牌型组合）。

const CHAPTERS := [
	{"id": "operations", "title": "第一章 · 基础与核心操作", "subtitle": "先学会摸打、碰杠、起手报听、抢杠胡与安顺捉鸡全部规则"},
	{"id": "patterns", "title": "第二章 · 全部胡牌牌型精讲", "subtitle": "每种牌型展示 3 种现实组合，并在真实牌桌亲手完成胡牌与结算"},
]

const ALL_STAGES := [
	# =========================================================================
	# 第一章 · 基础与核心操作 (7 关)
	# =========================================================================
	{
		"id": "op_discard",
		"index": 1,
		"chapter": "operations",
		"title": "摸牌与出牌（听牌自摸）",
		"score_tag": "基础 +4分",
		"goal_short": "整理手牌打出多余张，进入听牌后自摸胡牌",
		"rule_summary": "每局起手 13 张，轮到你再摸第 14 张后必须打出一张；凑齐「4 组面子 + 1 对将牌」即可成胡。\n提示：点击牌面选中后再点（或直接向上滑动）即可出牌。",
		"verify": {"must_win": true, "expected_pattern": "normal"},
		"examples": [
			{
				"label": "组合 A：全顺子平胡（四副顺子 + 一对将）",
				"melds": [],
				"hand": ["wan1", "wan2", "wan3", "tiao2", "tiao3", "tiao4", "tong4", "tong5", "tong6", "wan7", "wan8", "tong2", "tong2"],
				"win_tile": "wan9",
				"note": "7万8万两头等 6万/9万，凑成 789万 顺子与 2筒 将对成胡。",
			},
			{
				"label": "组合 B：顺刻混搭（三组顺子 + 一组暗刻 + 将牌）",
				"melds": [],
				"hand": ["wan1", "wan2", "wan3", "tiao5", "tiao5", "tiao5", "tong4", "tong5", "tong6", "wan7", "wan8", "tiao9", "tiao9"],
				"win_tile": "wan6",
				"note": "三条为刻子、其余三组为顺子，同样是最常见的平胡结构。",
			},
		],
		"dealer": 0,
		"red": 1,
		"white": 2,
		"seat_hands": [
			["wan1", "wan2", "wan3", "tiao2", "tiao3", "tiao4", "tong4", "tong5", "tong6", "wan7", "tong2", "tong9", "tiao8"],
			[],
			[],
			[],
		],
		"head_draws": [
			"wan8", # s0 turn0: 摸8万 -> 弃9筒
			"wan4", "tong3", "tiao1", # s1, s2, s3 junk draws
			"tong2", # s0 turn1: 摸2筒 -> 弃8条进入听牌(6万/9万)
			"wan5", "tiao6", "tong7",
			"wan9", # s0 turn2: 自摸9万
		],
		"tail_draws": [],
		"setup_moves": [],
		"opponent_script": [],
		"player_steps": [
			{
				"prompt": "第 1 步：刚摸进 8万（与 7万 搭子），请点击或上滑打出孤张「9筒」",
				"allowed_actions": ["discard"],
				"allowed_tiles": ["tong9"],
				"hint_tiles": ["tong9"],
				"wrong_hint": "这一步建议保留两头搭子与对子，请先打出孤张「9筒」。",
			},
			{
				"prompt": "第 2 步：已摸进第 2 张 2筒！请打出孤张「8条」进入听牌（听 6万 / 9万）",
				"allowed_actions": ["discard"],
				"allowed_tiles": ["tiao8"],
				"hint_tiles": ["tiao8"],
				"wrong_hint": "打出「8条」就能完美听 6万 与 9万，请出「8条」。",
			},
			{
				"prompt": "第 3 步：自摸 9万 成胡！请点击操作栏的「自摸」按钮",
				"allowed_actions": ["self_win"],
				"allowed_tiles": [],
				"hint_tiles": [],
				"wrong_hint": "已经成胡啦，请直接点击「自摸」完成本关。",
			},
		],
	},
	{
		"id": "op_pong",
		"index": 2,
		"chapter": "operations",
		"title": "碰牌与禁止打同张",
		"score_tag": "操作教学",
		"goal_short": "捕捉对手打出的第 3 张牌完成「碰」，快速进听自摸",
		"rule_summary": "手里有对子时，任何人打出第 3 张相同牌都能「碰」成明刻。注意：碰牌后当回合禁止立即再打同一张牌，需打另一张废牌。",
		"verify": {"must_win": true, "expected_action": "pong"},
		"examples": [
			{
				"label": "组合 A：碰牌后双碰听牌",
				"melds": [{"kind": "pung", "tile": "tiao5"}],
				"hand": ["wan2", "wan3", "wan4", "tong3", "tong4", "tong5", "wan8", "wan8", "tong7", "tong7"],
				"win_tile": "wan8",
				"note": "碰出五条后，手内两对（8万、7筒）形成双碰叫，来任意一对成刻即胡。",
			},
			{
				"label": "组合 B：碰牌后两面顺子听牌",
				"melds": [{"kind": "pung", "tile": "wan9"}],
				"hand": ["tiao2", "tiao3", "tiao4", "tong5", "tong6", "tong7", "wan6", "wan7", "tiao8", "tiao8"],
				"win_tile": "wan5",
				"note": "碰九万成刻后，留 6万7万 两头搭听 5万/8万，效率很高。",
			},
		],
		"dealer": 3,
		"red": 1,
		"white": 2,
		"seat_hands": [
			["wan2", "wan3", "wan4", "tiao5", "tiao5", "tong3", "tong4", "tong5", "wan8", "wan8", "tong7", "tong7", "tiao9"],
			[],
			[],
			["tiao5"],
		],
		"head_draws": [
			"tong1", # s3 draw
			"wan5", "tiao3", "tong2", # s1, s2, s3 after s0 pong+discard
			"wan8", # s0 draw -> 自摸 8万
		],
		"tail_draws": [],
		"setup_moves": [],
		"opponent_script": [
			{"seat": 3, "phase": "turn", "action": "discard", "tile": "tiao5"},
		],
		"player_steps": [
			{
				"prompt": "第 1 步：上家打出「5条」，你手上有对 5条！点击操作栏「碰」",
				"allowed_actions": ["pong"],
				"allowed_tiles": ["tiao5"],
				"hint_tiles": [],
				"wrong_hint": "本关演示碰牌进听，请点击「碰」按钮。",
			},
			{
				"prompt": "第 2 步：碰后不可出同张 5条，请打出「9条」双碰听牌（听 8万 / 7筒）",
				"allowed_actions": ["discard"],
				"allowed_tiles": ["tiao9"],
				"hint_tiles": ["tiao9"],
				"wrong_hint": "请打出孤张「9条」完成双碰听牌。",
			},
			{
				"prompt": "第 3 步：摸到 8万！点击「自摸」通关",
				"allowed_actions": ["self_win"],
				"allowed_tiles": [],
				"hint_tiles": [],
				"wrong_hint": "请点击「自摸」完成胡牌。",
			},
		],
	},
	{
		"id": "op_kong",
		"index": 3,
		"chapter": "operations",
		"title": "明杠、暗杠与杠上开花",
		"score_tag": "杠开 +5分",
		"goal_short": "体验明杠、暗杠连续补牌，从牌尾摸牌触发「杠上开花」",
		"rule_summary": "手握 3 张遇他家打第 4 张可「杠」（明杠）；自己回合手握 4 张可「暗杠」（注意若放弃当轮暗杠，该牌将被锁定以后不能再暗杠）。每次杠后从牌尾补摸，直接自摸即为「杠上开花（+5分）」。",
		"verify": {"must_win": true, "expected_flag": "kong_draw"},
		"examples": [
			{
				"label": "组合 A：明杠 + 暗杠双重杠上开花",
				"melds": [{"kind": "kong", "tile": "tiao6", "concealed": false}, {"kind": "kong", "tile": "tong5", "concealed": true}],
				"hand": ["wan2", "wan3", "wan4", "wan9", "wan9", "tong2", "tong2"],
				"win_tile": "tong2",
				"note": "明杠与暗杠均额外算杠分（+4分），杠后补摸直接成胡再加杠开 +5分。",
			},
			{
				"label": "组合 B：单暗杠牌尾自摸杠开",
				"melds": [{"kind": "kong", "tile": "wan1", "concealed": true}],
				"hand": ["tiao3", "tiao4", "tiao5", "tong4", "tong5", "tong6", "wan8", "wan8", "tiao7", "tiao7"],
				"win_tile": "wan8",
				"note": "暗杠前两巡对手看不到牌面，既赚杠分又隐蔽。",
			},
		],
		"dealer": 3,
		"red": 1,
		"white": 2,
		"seat_hands": [
			["wan2", "wan3", "wan4", "tiao6", "tiao6", "tiao6", "tong5", "tong5", "tong5", "wan9", "wan9", "tong2", "tong2"],
			[],
			[],
			["tiao6"],
		],
		"head_draws": ["wan5"],
		"tail_draws": ["tong5", "tong2"],
		"setup_moves": [],
		"opponent_script": [
			{"seat": 3, "phase": "turn", "action": "discard", "tile": "tiao6"},
		],
		"player_steps": [
			{
				"prompt": "第 1 步：上家打出第 4 张「6条」，点击操作栏「杠」（明杠）！",
				"allowed_actions": ["kong"],
				"allowed_tiles": ["tiao6"],
				"hint_tiles": [],
				"wrong_hint": "请点击「杠」完成明杠并从牌尾补摸。",
			},
			{
				"prompt": "第 2 步：牌尾补到了第 4 张「5筒」！点击「暗杠」按钮（5筒）继续补牌",
				"allowed_actions": ["concealed_kong"],
				"allowed_tiles": ["tong5"],
				"hint_tiles": [],
				"wrong_hint": "现在手里有 4 张 5筒，请点击「暗杠」图标继续操作。",
			},
			{
				"prompt": "第 3 步：牌尾补摸成第 3 张 2筒！点击「自摸」达成杠上开花！",
				"allowed_actions": ["self_win"],
				"allowed_tiles": [],
				"hint_tiles": [],
				"wrong_hint": "已杠上开花！点击「自摸」完成本关。",
			},
		],
	},
	{
		"id": "op_add_kong",
		"index": 4,
		"chapter": "operations",
		"title": "加杠与通行证胡牌",
		"score_tag": "加杠 +4分",
		"goal_short": "已有碰牌再摸到第 4 张时进行「加杠」并杠开自摸",
		"rule_summary": "之前「碰」出过明刻，后续自己又摸到第 4 张相同牌即可点「加杠」补摸。\n重要规则：拥有暗杠或加杠时，即使手里只有普通小牌也能直接点炮胡别人（通行证胡牌 +4分）。注意加杠时他家若正好听该张，可抢杠胡。",
		"verify": {"must_win": true, "expected_action": "add_kong", "expected_flag": "kong_draw"},
		"examples": [
			{
				"label": "组合 A：加杠补摸杠上开花",
				"melds": [{"kind": "add_kong", "tile": "wan5"}],
				"hand": ["wan2", "wan3", "wan4", "tiao4", "tiao5", "tiao6", "tong3", "tong3", "tong8", "tong8"],
				"win_tile": "tong3",
				"note": "先碰五万再自摸第四张五万加杠，从牌尾补摸三筒实现杠开。",
			},
			{
				"label": "组合 B：加杠通行证直接胡他人点炮",
				"melds": [{"kind": "add_kong", "tile": "tiao3"}],
				"hand": ["wan3", "wan4", "wan5", "tong2", "tong3", "tong4", "wan7", "wan8", "tiao9", "tiao9"],
				"win_tile": "wan6",
				"note": "普通无番小牌平时不能胡普通点炮，但有加杠或暗杠通行证就能直接胡！",
			},
		],
		"dealer": 0,
		"red": 1,
		"white": 2,
		"seat_hands": [
			["wan2", "wan3", "wan4", "tiao4", "tiao5", "tiao6", "tong3", "tong3", "tong8", "tong8", "wan5", "wan5", "wan9"],
			[],
			[],
			["wan5"],
		],
		"head_draws": [
			"tiao2", # setup s0 draw
			"tong1", # setup s3 draw
			"tiao7", # s3 draw
			"wan7", # s2 draw
			"wan6", # s1 draw
			"wan5", # s0 turn draw: 摸到第 4 张 5万！
		],
		"tail_draws": ["tong3"],
		"setup_moves": [
			{"seat": 0, "action": "discard", "tile": "wan9"},
			{"seat": 3, "action": "discard", "tile": "wan5"},
			{"seat": 0, "action": "pong", "tile": "wan5"},
			{"seat": 0, "action": "discard", "tile": "tiao2"},
		],
		"opponent_script": [],
		"player_steps": [
			{
				"prompt": "第 1 步：桌面已碰出五万，刚又摸到第 4 张 5万！请点击「加杠」",
				"allowed_actions": ["add_kong"],
				"allowed_tiles": ["wan5"],
				"hint_tiles": [],
				"wrong_hint": "请点击操作栏中的「加杠」按钮（5万）。",
			},
			{
				"prompt": "第 2 步：加杠安全通过，并从牌尾摸进 3筒！点击「自摸」过关",
				"allowed_actions": ["self_win"],
				"allowed_tiles": [],
				"hint_tiles": [],
				"wrong_hint": "请点击「自摸」完成本关。",
			},
		],
	},
	{
		"id": "op_ready",
		"index": 5,
		"chapter": "operations",
		"title": "起手报听（点击或上滑）",
		"score_tag": "报听 +24分",
		"goal_short": "第一巡听牌先点「报听」，再点击或上滑绿光牌完成报听",
		"rule_summary": "第 1 次摸牌且未碰杠出过牌时，若打掉某张后就听牌，操作栏会出现「报听」。点「报听」后手牌中可报听的张会亮起绿光，点击或直接向上滑动亮光牌即可锁定报听，胡牌额外 +24 分（且可点炮胡普通小牌）；报听后不可改牌，非自摸摸牌将自动打出。",
		"verify": {"must_win": true, "expected_flag": "ready"},
		"examples": [
			{
				"label": "组合 A：起手打一废张报听（双碰听牌）",
				"melds": [],
				"hand": ["wan1", "wan2", "wan3", "tiao2", "tiao3", "tiao4", "tong4", "tong5", "tong6", "tong7", "tong7", "wan8", "wan8"],
				"win_tile": "wan8",
				"note": "首巡打掉多余单张九条并报听，保留 7筒 与 8万 双碰叫。",
			},
			{
				"label": "组合 B：报听两面听牌（高进张率）",
				"melds": [],
				"hand": ["wan3", "wan4", "wan5", "tiao3", "tiao4", "tiao5", "tong2", "tong3", "tong4", "wan6", "wan7", "tong9", "tong9"],
				"win_tile": "wan5",
				"note": "两面口有 8 张可胡牌，报听后自动摸打几乎无视点炮防线。",
			},
		],
		"dealer": 0,
		"red": 1,
		"white": 2,
		"seat_hands": [
			["wan1", "wan2", "wan3", "tiao2", "tiao3", "tiao4", "tong4", "tong5", "tong6", "tong7", "tong7", "wan8", "wan8"],
			[],
			[],
			[],
		],
		"head_draws": [
			"tiao9", # s0 1st draw -> 报听弃9条
			"wan4", "tiao7", "tong2",
			"wan8", # s0 2nd draw -> ready_draw 自摸8万
		],
		"tail_draws": [],
		"setup_moves": [],
		"opponent_script": [],
		"player_steps": [
			{
				"prompt": "第 1 步：请先点击操作栏「报听」按钮，再点击或向上滑动亮起绿光的「9条」",
				"allowed_actions": ["ready"],
				"allowed_tiles": ["tiao9"],
				"hint_tiles": ["tiao9"],
				"wrong_hint": "请先点击「报听」按钮，再点击或上滑亮绿光的「9条」（若直接普通出牌就不会触发报听 +24 分）。",
			},
			{
				"prompt": "第 2 步：已报听并自动摸到 8万！点击「自摸」拿下报听 +24 分",
				"allowed_actions": ["self_win"],
				"allowed_tiles": [],
				"hint_tiles": [],
				"wrong_hint": "已自摸 8万，请点击「自摸」按钮通关。",
			},
		],
	},
	{
		"id": "op_rob_and_ron",
		"index": 6,
		"chapter": "operations",
		"title": "点炮规则与抢杠胡",
		"score_tag": "抢杠胡 +12分",
		"goal_short": "掌握安顺点炮限制，并当场「抢杠胡」惩罚他家加杠",
		"rule_summary": "安顺捉鸡非常讲究：普通小牌且无报听、无自杠时不能接胡他人普通弃牌！\n唯有以下特殊时刻可直接胡：大牌型、已报听、自带暗杠/加杠、对手杠后热炮，以及本关演练的——对手「加杠」时正好你听该牌，立刻「抢杠胡（+12分 + 对方烧鸡）」！",
		"verify": {"must_win": true, "expected_flag": "robbed_kong"},
		"examples": [
			{
				"label": "组合 A：两面听牌抢杠胡（6筒）",
				"melds": [],
				"hand": ["wan1", "wan2", "wan3", "tiao4", "tiao5", "tiao6", "wan7", "wan7", "wan7", "tong2", "tong2", "tong4", "tong5"],
				"win_tile": "tong6",
				"note": "虽为普通小牌，但因对家强行加杠 6筒，可直接抢杠成胡，且对家鸡分作废（烧鸡）。",
			},
			{
				"label": "组合 B：大牌型免通行证直接点炮胡（清一色为例）",
				"melds": [],
				"hand": ["wan1", "wan1", "wan1", "wan2", "wan3", "wan4", "wan5", "wan6", "wan7", "wan8", "wan8", "wan2", "wan3"],
				"win_tile": "wan4",
				"note": "清一色、大对子、小七对等番型属于大牌，无论何时他家点炮都可直接点击「胡」。",
			},
		],
		"dealer": 0,
		"red": 1,
		"white": 2,
		"seat_hands": [
			["wan1", "wan2", "wan3", "tiao4", "tiao5", "tiao6", "wan7", "wan7", "wan7", "tong2", "tong2", "tong4", "tong5"],
			[],
			["tong6"],
			["tong6", "tong6", "wan4"],
		],
		"head_draws": [
			"tiao9", # setup s0
			"tong1", # setup s3
			"wan5", # setup s2
			"wan6", # setup s2
			"wan8", # setup s1
			"tiao2", # setup s0
			"tong6", # s3 draws 4th tong6 and add_kongs!
		],
		"tail_draws": [],
		"setup_moves": [
			{"seat": 0, "action": "discard", "tile": "tiao9"},
			{"seat": 3, "action": "discard", "tile": "tong1"},
			{"seat": 2, "action": "discard", "tile": "tong6"},
			{"seat": 3, "action": "pong", "tile": "tong6"},
			{"seat": 3, "action": "discard", "tile": "wan4"},
			{"seat": 2, "action": "discard", "tile": "wan5"},
			{"seat": 1, "action": "discard", "tile": "wan8"},
			{"seat": 0, "action": "discard", "tile": "tiao2"},
		],
		"opponent_script": [
			{"seat": 3, "phase": "turn", "action": "add_kong", "tile": "tong6"},
		],
		"player_steps": [
			{
				"prompt": "下家已对 6筒 加杠！正好落在你的 4筒5筒 听口上——立即点击「胡」触发抢杠胡！",
				"allowed_actions": ["win"],
				"allowed_tiles": ["tong6"],
				"hint_tiles": [],
				"wrong_hint": "千万别错过抢杠胡！请点击「胡」按钮。",
			},
		],
	},
	{
		"id": "op_chicken",
		"index": 7,
		"chapter": "operations",
		"title": "安顺捉鸡（冲锋鸡与金鸡）",
		"score_tag": "冲锋金鸡 ×8分",
		"goal_short": "率先打出「一条」锁定冲锋鸡，自摸后翻出「九条」变身冲锋金鸡",
		"rule_summary": "「一条（幺鸡）」和「八筒」是固定鸡牌。全局最先打出的那张一条或八筒成为「冲锋鸡（+4分）」，其余打/手/碰鸡 +2分。胡牌后从牌墙头翻出 1 张「翻牌」，其同花色上下相邻张成为翻鸡；若一条或八筒恰在其中则翻倍变身「金鸡」！",
		"verify": {"must_win": true, "expected_flag": "charge_chicken"},
		"examples": [
			{
				"label": "组合 A：首打幺鸡占冲锋鸡 + 翻九条变冲锋金鸡",
				"melds": [],
				"hand": ["wan2", "wan3", "wan4", "tiao4", "tiao5", "tiao6", "tong3", "tong4", "tong5", "wan8", "wan8", "tong6", "tong6"],
				"win_tile": "wan8",
				"note": "开局抢打「一条」占冲锋鸡（+4）；胡牌后牌墙头翻出「九条」（上下张 8条/9条/1条），使一条升级为 8 分冲锋金鸡！",
			},
			{
				"label": "组合 B：手捏八筒与一条双鸡成胡（叫牌鸡各 +2分）",
				"melds": [],
				"hand": ["tiao1", "tiao2", "tiao3", "tong7", "tong8", "tong9", "wan4", "wan5", "wan6", "wan2", "wan2", "tong8", "tong8"],
				"win_tile": "wan2",
				"note": "只要自己已叫牌或胡牌，手中、副露及安全打出的每张一条/八筒都能收鸡分！",
			},
		],
		"dealer": 0,
		"red": 1,
		"white": 2,
		"seat_hands": [
			["wan2", "wan3", "wan4", "tiao4", "tiao5", "tiao6", "tong3", "tong4", "tong5", "wan8", "wan8", "tong6", "tiao1"],
			[],
			[],
			[],
		],
		"head_draws": [
			"tong6", # s0 1st draw -> 抢打 tiao1 占冲锋鸡
			"wan5", "tiao3", "tong2",
			"wan8", # s0 self_win!
			"tiao9", # next peek_head -> 翻出九条 -> tiao1 变冲锋金鸡！
		],
		"tail_draws": [],
		"setup_moves": [],
		"opponent_script": [],
		"player_steps": [
			{
				"prompt": "第 1 步：摸到 6筒 成双对叫了！赶紧抢先打出「一条」抢占首张冲锋鸡！",
				"allowed_actions": ["discard"],
				"allowed_tiles": ["tiao1"],
				"hint_tiles": ["tiao1"],
				"wrong_hint": "请打出「一条」抢占全局首张冲锋鸡（+4分，若翻中金鸡就是 +8分！）。",
			},
			{
				"prompt": "第 2 步：自摸 8万 成胡！点击「自摸」看九条如何把冲锋鸡翻成金鸡！",
				"allowed_actions": ["self_win"],
				"allowed_tiles": [],
				"hint_tiles": [],
				"wrong_hint": "请点击「自摸」查看翻鸡结算明细。",
			},
		],
	},

	# =========================================================================
	# 第二章 · 全部胡牌牌型 (10 关，每关 3 种不同现实牌型组合)
	# =========================================================================
	{
		"id": "pat_normal",
		"index": 8,
		"chapter": "patterns",
		"title": "平胡（基础 / 干扣 / 大干扣）",
		"score_tag": "+4 / +14 / +24分",
		"goal_short": "认识最常见的基础平胡与无鸡干扣/大干扣奖励",
		"rule_summary": "由任意 4 组面子（顺子/刻子）加 1 对将牌组成。安顺特色：若普通自摸且你完全无鸡无杠则触发「干扣（+14分）」；若全场叫牌家都无鸡无杠，更升级为「大干扣（+24分）」！",
		"verify": {"must_win": true, "expected_pattern": "normal"},
		"examples": [
			{
				"label": "组合 1：门清三花色全顺子平胡",
				"melds": [],
				"hand": ["wan1", "wan2", "wan3", "tiao3", "tiao4", "tiao5", "tong6", "tong7", "tong8", "wan6", "wan7", "tiao9", "tiao9"],
				"win_tile": "wan8",
				"note": "四组全是顺子、没有一条/八筒也没有杠牌，是干扣最典型的起手结构。",
			},
			{
				"label": "组合 2：顺子与刻子混搭平胡",
				"melds": [],
				"hand": ["wan4", "wan4", "wan4", "tiao2", "tiao3", "tiao4", "tong5", "tong6", "tong7", "tiao8", "tiao8", "tong3", "tong4"],
				"win_tile": "tong2",
				"note": "含两组以上顺子且带一组刻子，同样计普通平胡（注意区别于全刻的「大对子」）。",
			},
			{
				"label": "组合 3：带碰副露的快速平胡",
				"melds": [{"kind": "pung", "tile": "tong2"}],
				"hand": ["wan2", "wan3", "wan4", "tiao6", "tiao7", "tiao8", "wan5", "wan6", "tiao9", "tiao9"],
				"win_tile": "wan7",
				"note": "已有碰牌副露加快速度；记住：带副露时通常只能自摸，或需有暗杠/加杠通行证才能接点炮。",
			},
		],
		"dealer": 0,
		"red": 1,
		"white": 2,
		"seat_hands": [
			["wan1", "wan2", "wan3", "tiao3", "tiao4", "tiao5", "tong6", "tong7", "tong8", "wan6", "wan7", "tiao9", "tiao2"],
			[],
			[],
			[],
		],
		"head_draws": ["tiao9", "wan5", "tong3", "tiao6", "wan8"],
		"tail_draws": [],
		"setup_moves": [],
		"opponent_script": [],
		"player_steps": [
			{
				"prompt": "第 1 步：刚摸成 9条 对子将牌！打出多余「2条」保留 6万7万 两头听牌",
				"allowed_actions": ["discard"],
				"allowed_tiles": ["tiao2"],
				"hint_tiles": ["tiao2"],
				"wrong_hint": "请打出「2条」，保留 6万7万 听 5万/8万。",
			},
			{
				"prompt": "第 2 步：自摸 8万！点击「自摸」完成平胡过关",
				"allowed_actions": ["self_win"],
				"allowed_tiles": [],
				"hint_tiles": [],
				"wrong_hint": "请点击「自摸」。",
			},
		],
	},
	{
		"id": "pat_all_triplets",
		"index": 9,
		"chapter": "patterns",
		"title": "大对子（对对胡）",
		"score_tag": "+14分",
		"goal_short": "弃掉混色杂张，保留纯刻/对子牌型完成「大对子」",
		"rule_summary": "4 组面子全部是刻子（三张同牌）或杠（不含任何顺子），再加 1 对将牌。大对子属于大牌型，可以直接点炮胡牌！",
		"verify": {"must_win": true, "expected_pattern": "all_triplets"},
		"examples": [
			{
				"label": "组合 1：门清暗刻大对子",
				"melds": [],
				"hand": ["wan2", "wan2", "wan2", "tiao5", "tiao5", "tiao5", "tong3", "tong3", "tong3", "tong8", "tong8", "wan9", "wan9"],
				"win_tile": "tong8",
				"note": "全靠自己摸出四组刻子加一对将，隐蔽性极强。",
			},
			{
				"label": "组合 2：碰牌混合大对子",
				"melds": [{"kind": "pung", "tile": "tiao4"}, {"kind": "pung", "tile": "tong7"}],
				"hand": ["wan3", "wan3", "wan3", "wan8", "wan8", "tiao9", "tiao9"],
				"win_tile": "tiao9",
				"note": "碰出两副或三副刻子，手留双碰对子听牌，实战最容易做出。",
			},
			{
				"label": "组合 3：含暗杠/明杠的大对子",
				"melds": [{"kind": "kong", "tile": "wan6", "concealed": true}, {"kind": "pung", "tile": "tiao2"}],
				"hand": ["tong1", "tong1", "tong1", "tong5", "tong5", "wan9", "wan9"],
				"win_tile": "wan9",
				"note": "只要还留有暗杠/门清余对（副露数 < 4），杠照样计「大对子 +14分」并叠加杠分！",
			},
		],
		"dealer": 0,
		"red": 1,
		"white": 2,
		"seat_hands": [
			["wan2", "wan2", "wan2", "tiao5", "tiao5", "tiao5", "tong3", "tong3", "tong3", "tong8", "tong8", "wan9", "tiao7"],
			[],
			[],
			[],
		],
		"head_draws": ["wan9", "wan4", "tong2", "tiao4", "tong8"],
		"tail_draws": [],
		"setup_moves": [],
		"opponent_script": [],
		"player_steps": [
			{
				"prompt": "第 1 步：摸到第 2 张 9万！请果断打出「7条」，保留纯对/刻双碰叫大对子",
				"allowed_actions": ["discard"],
				"allowed_tiles": ["tiao7"],
				"hint_tiles": ["tiao7"],
				"wrong_hint": "请打出杂张「7条」听 8筒 与 9万 大对子。",
			},
			{
				"prompt": "第 2 步：自摸 8筒（还顺带多 1 只鸡牌）！点击「自摸」",
				"allowed_actions": ["self_win"],
				"allowed_tiles": [],
				"hint_tiles": [],
				"wrong_hint": "请点击「自摸」。",
			},
		],
	},
	{
		"id": "pat_big_triplet_single",
		"index": 10,
		"chapter": "patterns",
		"title": "大对子单吊",
		"score_tag": "+24分",
		"goal_short": "完成第 4 组碰牌后手留独张，亲手「单吊」成胡（+24分）",
		"rule_summary": "手牌已亮出整整 4 组固定的碰/杠副露（花色不止一种），手里只剩最后 1 张单牌单吊成将，即为「大对子单吊（+24分，替代大对子 +14分）」。注意：手里未碰出的暗刻单吊不算大对子单吊！",
		"verify": {"must_win": true, "expected_pattern": "big_triplet_single_wait"},
		"examples": [
			{
				"label": "组合 1：四碰全亮手牌剩独张单吊",
				"melds": [{"kind": "pung", "tile": "wan2"}, {"kind": "pung", "tile": "tiao4"}, {"kind": "pung", "tile": "tong6"}, {"kind": "pung", "tile": "wan8"}],
				"hand": ["tiao9"],
				"win_tile": "tiao9",
				"note": "桌面 4 组碰刻 + 手牌只剩 1 张 9条，再摸或接点炮 9条 即成。",
			},
			{
				"label": "组合 2：三碰一明杠单吊",
				"melds": [{"kind": "pung", "tile": "wan1"}, {"kind": "pung", "tile": "tiao3"}, {"kind": "kong", "tile": "tong4", "concealed": false}, {"kind": "pung", "tile": "wan7"}],
				"hand": ["tong9"],
				"win_tile": "tong9",
				"note": "4 组里既有碰又有杠完全符合「4 固定副露 + 1 单吊」条件。",
			},
			{
				"label": "组合 3：双碰双暗杠单吊",
				"melds": [{"kind": "kong", "tile": "wan5", "concealed": true}, {"kind": "kong", "tile": "tiao8", "concealed": true}, {"kind": "pung", "tile": "tong2"}, {"kind": "pung", "tile": "tong5"}],
				"hand": ["wan9"],
				"win_tile": "wan9",
				"note": "哪怕混有暗杠，只要桌面凑足 4 副露且手剩 1 张单吊就计 +24分。",
			},
		],
		"dealer": 0,
		"red": 1,
		"white": 2,
		"seat_hands": [
			["wan2", "wan2", "tiao4", "tiao4", "tong6", "tong6", "wan8", "wan8", "tiao9", "wan3", "wan5", "tiao2", "tong9"],
			[],
			[],
			["wan2", "tiao4", "tong6", "wan8"],
		],
		"head_draws": [
			"wan4", # setup s0
			"tiao1", # setup s3
			"tiao7", # setup s3
			"tong3", # setup s3
			"wan6", # s3 draws before discarding wan8
			"tiao8", # s3 draw
			"tong5", # s2 draw
			"wan7", # s1 draw
			"tiao9", # s0 single-wait self_win!
		],
		"tail_draws": [],
		"setup_moves": [
			{"seat": 0, "action": "discard", "tile": "wan3"},
			{"seat": 3, "action": "discard", "tile": "wan2"},
			{"seat": 0, "action": "pong", "tile": "wan2"},
			{"seat": 0, "action": "discard", "tile": "wan5"},
			{"seat": 3, "action": "discard", "tile": "tiao4"},
			{"seat": 0, "action": "pong", "tile": "tiao4"},
			{"seat": 0, "action": "discard", "tile": "tiao2"},
			{"seat": 3, "action": "discard", "tile": "tong6"},
			{"seat": 0, "action": "pong", "tile": "tong6"},
			{"seat": 0, "action": "discard", "tile": "wan4"},
		],
		"opponent_script": [
			{"seat": 3, "phase": "turn", "action": "discard", "tile": "wan8"},
		],
		"player_steps": [
			{
				"prompt": "第 1 步：你已碰出 3 副露，下家刚好打出「8万」！立即点「碰」凑齐 4 副露",
				"allowed_actions": ["pong"],
				"allowed_tiles": ["wan8"],
				"hint_tiles": [],
				"wrong_hint": "请点击「碰」形成 4 副露单吊状态。",
			},
			{
				"prompt": "第 2 步：请打出多余「9筒」，手里只剩独张「9条」实现单吊听牌！",
				"allowed_actions": ["discard"],
				"allowed_tiles": ["tong9"],
				"hint_tiles": ["tong9"],
				"wrong_hint": "请打出「9筒」让手里仅剩 1 张 9条（大对子单吊）。",
			},
			{
				"prompt": "第 3 步：自摸 9条！点击「自摸」触发大对子单吊（+24分）",
				"allowed_actions": ["self_win"],
				"allowed_tiles": [],
				"hint_tiles": [],
				"wrong_hint": "请点击「自摸」。",
			},
		],
	},
	{
		"id": "pat_seven_pairs",
		"index": 11,
		"chapter": "patterns",
		"title": "小七对",
		"score_tag": "+24分",
		"goal_short": "全程保持门清，凑齐 7 个不同对子成胡",
		"rule_summary": "不能有任何碰/杠副露（门清），14 张牌恰好两两成对构成 7 对。小七对是大牌型，无需报听即可接炮或自摸（+24分）。",
		"verify": {"must_win": true, "expected_pattern": "seven_pairs"},
		"examples": [
			{
				"label": "组合 1：三花色经典散对（7 组不同对）",
				"melds": [],
				"hand": ["wan2", "wan2", "wan5", "wan5", "tiao3", "tiao3", "tiao7", "tiao7", "tong4", "tong4", "tong8", "tong8", "wan7"],
				"win_tile": "wan7",
				"note": "花色混搭最容易集齐 7 对，但遇到他人打出的第 3 张牌切忌乱碰，一碰就破七对！",
			},
			{
				"label": "组合 2：顺连七对型（二三四万成对 + 散对）",
				"melds": [],
				"hand": ["wan2", "wan2", "wan3", "wan3", "wan4", "wan4", "tiao5", "tiao5", "tiao6", "tiao6", "tong2", "tong2", "tong9"],
				"win_tile": "tong9",
				"note": "即使包含连续对子（如223344万），依然按小七对算分（+24分），远高于平胡。",
			},
			{
				"label": "组合 3：手已有 4 张同牌但胡另一张边对（易错对比！）",
				"melds": [],
				"hand": ["wan3", "wan3", "wan3", "wan3", "tiao2", "tiao2", "tiao6", "tiao6", "tong1", "tong1", "tong5", "tong5", "tong9"],
				"win_tile": "tong9",
				"note": "关键规则细节：手里虽有 4 张 3万，但最后胡的是 9筒 对子而不是第 4 张 3万，安顺规则判为「小七对（+24分）」，而非龙七对！",
			},
		],
		"dealer": 0,
		"red": 1,
		"white": 2,
		"seat_hands": [
			["wan2", "wan2", "wan5", "wan5", "tiao3", "tiao3", "tiao7", "tiao7", "tong4", "tong4", "tong8", "wan7", "tiao9"],
			[],
			[],
			[],
		],
		"head_draws": ["tong8", "wan9", "tiao4", "tong1", "wan7"],
		"tail_draws": [],
		"setup_moves": [],
		"opponent_script": [],
		"player_steps": [
			{
				"prompt": "第 1 步：刚摸进成对的「8筒」（现在已有 6 对）！打出孤张「9条」听 7万 小七对",
				"allowed_actions": ["discard"],
				"allowed_tiles": ["tiao9"],
				"hint_tiles": ["tiao9"],
				"wrong_hint": "请保留 6 个对子 + 单张 7万，打掉「9条」。",
			},
			{
				"prompt": "第 2 步：摸到最后一张 7万 配成第 7 对！点击「自摸」",
				"allowed_actions": ["self_win"],
				"allowed_tiles": [],
				"hint_tiles": [],
				"wrong_hint": "请点击「自摸」。",
			},
		],
	},
	{
		"id": "pat_dragon_seven",
		"index": 12,
		"chapter": "patterns",
		"title": "龙七对",
		"score_tag": "+44分",
		"goal_short": "保留 3 张同牌做单吊龙眼，亲手补出第 4 张成「龙七对」",
		"rule_summary": "7 对牌中含有一组 4 张相同的牌，并且**胡牌张正好凑成那第 4 张同牌**（不能当普通暗杠开出去！），替代小七对计「龙七对（+44分）」。",
		"verify": {"must_win": true, "expected_pattern": "dragon_seven_pairs"},
		"examples": [
			{
				"label": "组合 1：五对 + 三张同牌单吊第 4 张（最常见形态）",
				"melds": [],
				"hand": ["wan2", "wan2", "wan6", "wan6", "tiao3", "tiao3", "tiao8", "tiao8", "tong1", "tong1", "tong6", "tong6", "tong6"],
				"win_tile": "tong6",
				"note": "手里 5 个对子 + 3 张 6筒，最后胡到第 4 张 6筒即成龙七对（切忌把第 4 张开成暗杠）。",
			},
			{
				"label": "组合 2：带八筒鸡的对子龙七对",
				"melds": [],
				"hand": ["wan4", "wan4", "wan9", "wan9", "tiao2", "tiao2", "tong8", "tong8", "tong3", "tong3", "wan5", "wan5", "wan5"],
				"win_tile": "wan5",
				"note": "对八筒不仅保住七对结构，叫牌后还能额外收 2 张八筒鸡分（+4分）。",
			},
			{
				"label": "组合 3：手内含两组 4 张（双龙汇）胡其中第 4 张",
				"melds": [],
				"hand": ["wan1", "wan1", "wan1", "wan1", "tiao4", "tiao4", "tiao7", "tiao7", "tong5", "tong5", "tong9", "tong9", "tong9"],
				"win_tile": "tong9",
				"note": "哪怕同时持有两组 4 张，仍计龙七对 44 分（不累加多龙），需靠胡第 4 张 9筒 触发。",
			},
		],
		"dealer": 0,
		"red": 1,
		"white": 2,
		"seat_hands": [
			["wan2", "wan2", "wan6", "wan6", "tiao3", "tiao3", "tiao8", "tiao8", "tong1", "tong1", "tong6", "tong6", "tiao9"],
			[],
			[],
			[],
		],
		"head_draws": ["tong6", "wan3", "tiao4", "tong2", "tong6"],
		"tail_draws": [],
		"setup_moves": [],
		"opponent_script": [],
		"player_steps": [
			{
				"prompt": "第 1 步：刚摸到第 3 张「6筒」！切掉废牌「9条」，专等第 4 张 6筒 凑龙七对！",
				"allowed_actions": ["discard"],
				"allowed_tiles": ["tiao9"],
				"hint_tiles": ["tiao9"],
				"wrong_hint": "请打出「9条」，留下 5 对 + 3 张 6筒 单钓第 4 张 6筒。",
			},
			{
				"prompt": "第 2 步：第 4 张 6筒 如期而至（+44分）！请直接点击「自摸」（不要暗杠）",
				"allowed_actions": ["self_win"],
				"allowed_tiles": [],
				"hint_tiles": [],
				"wrong_hint": "请直接点击「自摸」完成龙七对！",
			},
		],
	},
	{
		"id": "pat_flush",
		"index": 13,
		"chapter": "patterns",
		"title": "清一色",
		"score_tag": "+24分",
		"goal_short": "清理所有杂色牌，整副牌统一为同一种花色（清一色）",
		"rule_summary": "手牌与所有碰/杠副露全部来自同一种花色（全万、全条或全筒），组成正常 4 面子 1 将即可胡「清一色（+24分）」，支持直接接炮！",
		"verify": {"must_win": true, "expected_pattern": "flush"},
		"examples": [
			{
				"label": "组合 1：门清全万字平顺清一色",
				"melds": [],
				"hand": ["wan1", "wan1", "wan1", "wan2", "wan3", "wan4", "wan5", "wan6", "wan7", "wan8", "wan8", "wan3", "wan4"],
				"win_tile": "wan5",
				"note": "同花色多组连牌常形成「多听口」，一炮两三响也不罕见。",
			},
			{
				"label": "组合 2：带碰牌的全条子清一色",
				"melds": [{"kind": "pung", "tile": "tiao2"}],
				"hand": ["tiao3", "tiao4", "tiao5", "tiao6", "tiao7", "tiao8", "tiao9", "tiao9", "tiao4", "tiao5"],
				"win_tile": "tiao6",
				"note": "只能碰同花色的牌！碰完同样满足清一色（+24分）。",
			},
			{
				"label": "组合 3：带暗杠的全筒子清一色（常附带八筒鸡）",
				"melds": [{"kind": "kong", "tile": "tong8", "concealed": true}],
				"hand": ["tong1", "tong2", "tong3", "tong4", "tong5", "tong6", "tong7", "tong7", "tong2", "tong3"],
				"win_tile": "tong4",
				"note": "全筒子清一色配暗杠八筒，还能把八筒鸡牌稳稳收入囊中。",
			},
		],
		"dealer": 0,
		"red": 1,
		"white": 2,
		"seat_hands": [
			["wan1", "wan1", "wan1", "wan2", "wan3", "wan4", "wan5", "wan6", "wan7", "wan8", "wan3", "wan4", "tiao9"],
			[],
			[],
			[],
		],
		"head_draws": ["wan8", "tiao5", "tong3", "tiao7", "wan5"],
		"tail_draws": [],
		"setup_moves": [],
		"opponent_script": [],
		"player_steps": [
			{
				"prompt": "第 1 步：刚摸进成对「8万」！请果断打出唯一杂色「9条」听清一色 2万/5万",
				"allowed_actions": ["discard"],
				"allowed_tiles": ["tiao9"],
				"hint_tiles": ["tiao9"],
				"wrong_hint": "请切掉杂色「9条」，集齐纯净全万字清一色！",
			},
			{
				"prompt": "第 2 步：自摸 5万！点击「自摸」完成清一色",
				"allowed_actions": ["self_win"],
				"allowed_tiles": [],
				"hint_tiles": [],
				"wrong_hint": "请点击「自摸」。",
			},
		],
	},
	{
		"id": "pat_clean_big_triplets",
		"index": 14,
		"chapter": "patterns",
		"title": "清大对（清一色大对子）",
		"score_tag": "+34分",
		"goal_short": "清一色 + 大对子强强叠加，达成「清大对（+34分）」",
		"rule_summary": "全手牌（含碰杠副露）既属于同一种花色（清一色），又全部为刻子/杠 + 一对将（大对子），替代分计「清大对（+34分）」。",
		"verify": {"must_win": true, "expected_pattern": "clean_big_triplets"},
		"examples": [
			{
				"label": "组合 1：门清全万字暗刻清大对",
				"melds": [],
				"hand": ["wan2", "wan2", "wan2", "wan4", "wan4", "wan4", "wan6", "wan6", "wan6", "wan8", "wan8", "wan9", "wan9"],
				"win_tile": "wan8",
				"note": "同花色做大对子时，同花色的废对/顺张经常互相牵制，切牌要果断保刻。",
			},
			{
				"label": "组合 2：全条子两碰清大对",
				"melds": [{"kind": "pung", "tile": "tiao2"}, {"kind": "pung", "tile": "tiao5"}],
				"hand": ["tiao7", "tiao7", "tiao7", "tiao1", "tiao1", "tiao9", "tiao9"],
				"win_tile": "tiao1",
				"note": "两副碰刻配两对双碰听，是一条鸡与清大对的黄金组合。",
			},
			{
				"label": "组合 3：全筒子含杠清大对",
				"melds": [{"kind": "kong", "tile": "tong3", "concealed": false}, {"kind": "pung", "tile": "tong6"}],
				"hand": ["tong1", "tong1", "tong1", "tong8", "tong8", "tong9", "tong9"],
				"win_tile": "tong8",
				"note": "同花色含明/暗杠（副露 < 4），胡牌仍按「清大对 +34」并另收杠分与八筒鸡。",
			},
		],
		"dealer": 0,
		"red": 1,
		"white": 2,
		"seat_hands": [
			["wan2", "wan2", "wan2", "wan4", "wan4", "wan4", "wan6", "wan6", "wan6", "wan8", "wan8", "wan9", "tong5"],
			[],
			[],
			[],
		],
		"head_draws": ["wan9", "tiao3", "tong7", "tiao6", "wan8"],
		"tail_draws": [],
		"setup_moves": [],
		"opponent_script": [],
		"player_steps": [
			{
				"prompt": "第 1 步：9万 成对了！打掉杂张「5筒」，锁定全万字「清大对」听 8万/9万",
				"allowed_actions": ["discard"],
				"allowed_tiles": ["tong5"],
				"hint_tiles": ["tong5"],
				"wrong_hint": "请打出最后一张杂牌「5筒」。",
			},
			{
				"prompt": "第 2 步：自摸 8万！点击「自摸」达成清大对（+34分）",
				"allowed_actions": ["self_win"],
				"allowed_tiles": [],
				"hint_tiles": [],
				"wrong_hint": "请点击「自摸」。",
			},
		],
	},
	{
		"id": "pat_clean_seven",
		"index": 15,
		"chapter": "patterns",
		"title": "清七对",
		"score_tag": "+44分",
		"goal_short": "全同花色且门清 7 对，达成高番「清七对（+44分）」",
		"rule_summary": "清一色 + 小七对的叠加牌型：门清无碰杠、全副牌同花色、恰成 7 对（且胡牌张不是第 4 张），替代分计「清七对（+44分）」。",
		"verify": {"must_win": true, "expected_pattern": "clean_seven_pairs"},
		"examples": [
			{
				"label": "组合 1：全万字分散七对",
				"melds": [],
				"hand": ["wan1", "wan1", "wan2", "wan2", "wan4", "wan4", "wan6", "wan6", "wan8", "wan8", "wan9", "wan9", "wan7"],
				"win_tile": "wan7",
				"note": "同花色跳格凑成 6 对后单钓 7万 成 7 对。",
			},
			{
				"label": "组合 2：全条子连对阶梯（22334455条 + 散对）",
				"melds": [],
				"hand": ["tiao2", "tiao2", "tiao3", "tiao3", "tiao4", "tiao4", "tiao5", "tiao5", "tiao7", "tiao7", "tiao9", "tiao9", "tiao1"],
				"win_tile": "tiao1",
				"note": "同一组连对 22334455条 既能拆成顺子（清一色 24分）也能拆成对子（清七对 44分），系统自动按最高分「清七对 +44分」结算！",
			},
			{
				"label": "组合 3：全筒子含八筒金鸡潜力清七对",
				"melds": [],
				"hand": ["tong1", "tong1", "tong3", "tong3", "tong5", "tong5", "tong6", "tong6", "tong8", "tong8", "tong9", "tong9", "tong2"],
				"win_tile": "tong2",
				"note": "全筒清七对天然常握八筒对子，牌型分 + 鸡分爆炸。",
			},
		],
		"dealer": 0,
		"red": 1,
		"white": 2,
		"seat_hands": [
			["wan1", "wan1", "wan2", "wan2", "wan4", "wan4", "wan6", "wan6", "wan8", "wan8", "wan9", "wan7", "tiao3"],
			[],
			[],
			[],
		],
		"head_draws": ["wan9", "tiao6", "tong4", "tiao8", "wan7"],
		"tail_draws": [],
		"setup_moves": [],
		"opponent_script": [],
		"player_steps": [
			{
				"prompt": "第 1 步：摸到第 2 张 9万！请打掉杂色「3条」听 7万 清七对",
				"allowed_actions": ["discard"],
				"allowed_tiles": ["tiao3"],
				"hint_tiles": ["tiao3"],
				"wrong_hint": "请打出杂色「3条」，保住全万清七对。",
			},
			{
				"prompt": "第 2 步：自摸 7万！点击「自摸」拿下清七对（+44分）",
				"allowed_actions": ["self_win"],
				"allowed_tiles": [],
				"hint_tiles": [],
				"wrong_hint": "请点击「自摸」。",
			},
		],
	},
	{
		"id": "pat_clean_single_wait",
		"index": 16,
		"chapter": "patterns",
		"title": "清单吊（清一色大对子单吊）",
		"score_tag": "+54分",
		"goal_short": "全同花色 4 副碰/杠 + 独张单吊，成就顶尖「清单吊（+54分）」",
		"rule_summary": "全手牌与全部 4 组固定碰/杠副露皆为同一种花色，手里只剩最后 1 张单牌单吊成将，是安顺捉鸡第二高番型「清单吊（+54分）」。",
		"verify": {"must_win": true, "expected_pattern": "clean_single_wait"},
		"examples": [
			{
				"label": "组合 1：全万字四碰清单吊",
				"melds": [{"kind": "pung", "tile": "wan1"}, {"kind": "pung", "tile": "wan3"}, {"kind": "pung", "tile": "wan5"}, {"kind": "pung", "tile": "wan7"}],
				"hand": ["wan9"],
				"win_tile": "wan9",
				"note": "同花色碰出 4 副，只剩独张 9万 单吊。",
			},
			{
				"label": "组合 2：全条子三碰一杠清单吊",
				"melds": [{"kind": "pung", "tile": "tiao1"}, {"kind": "kong", "tile": "tiao3", "concealed": false}, {"kind": "pung", "tile": "tiao5"}, {"kind": "pung", "tile": "tiao7"}],
				"hand": ["tiao9"],
				"win_tile": "tiao9",
				"note": "同一条子花色带杠同样计 54 分，且含幺鸡鸡分。",
			},
			{
				"label": "组合 3：全筒子双碰双暗杠清单吊",
				"melds": [{"kind": "kong", "tile": "tong2", "concealed": true}, {"kind": "kong", "tile": "tong4", "concealed": true}, {"kind": "pung", "tile": "tong6"}, {"kind": "pung", "tile": "tong8"}],
				"hand": ["tong9"],
				"win_tile": "tong9",
				"note": "四副同花色固定面子配最后 1 张单牌即成清单吊。",
			},
		],
		"dealer": 0,
		"red": 1,
		"white": 2,
		"seat_hands": [
			["tiao1", "tiao1", "tiao3", "tiao3", "tiao5", "tiao5", "tiao7", "tiao7", "tiao9", "wan1", "wan2", "tong1", "tong2"],
			[],
			[],
			["tiao1", "tiao3", "tiao5", "tiao7"],
		],
		"head_draws": [
			"wan3", # setup s0
			"tong4", # setup s3
			"wan7", # setup s3
			"tong7", # setup s3
			"wan6", # s3 before discard tiao7
			"wan8", # s3
			"tong3", # s2
			"wan4", # s1
			"tiao9", # s0 win!
		],
		"tail_draws": [],
		"setup_moves": [
			{"seat": 0, "action": "discard", "tile": "wan1"},
			{"seat": 3, "action": "discard", "tile": "tiao1"},
			{"seat": 0, "action": "pong", "tile": "tiao1"},
			{"seat": 0, "action": "discard", "tile": "wan2"},
			{"seat": 3, "action": "discard", "tile": "tiao3"},
			{"seat": 0, "action": "pong", "tile": "tiao3"},
			{"seat": 0, "action": "discard", "tile": "tong1"},
			{"seat": 3, "action": "discard", "tile": "tiao5"},
			{"seat": 0, "action": "pong", "tile": "tiao5"},
			{"seat": 0, "action": "discard", "tile": "wan3"},
		],
		"opponent_script": [
			{"seat": 3, "phase": "turn", "action": "discard", "tile": "tiao7"},
		],
		"player_steps": [
			{
				"prompt": "第 1 步：你已碰出一、三、五条！下家又打出「7条」，点「碰」凑齐第 4 副条子！",
				"allowed_actions": ["pong"],
				"allowed_tiles": ["tiao7"],
				"hint_tiles": [],
				"wrong_hint": "请点击「碰」完成第 4 组条子副露。",
			},
			{
				"prompt": "第 2 步：清出最后一张杂牌「2筒」，单吊「9条」冲刺清单吊 +54 分！",
				"allowed_actions": ["discard"],
				"allowed_tiles": ["tong2"],
				"hint_tiles": ["tong2"],
				"wrong_hint": "请打掉最后的杂色牌「2筒」。",
			},
			{
				"prompt": "第 3 步：自摸 9条！点击「自摸」达成清单吊（+54分）",
				"allowed_actions": ["self_win"],
				"allowed_tiles": [],
				"hint_tiles": [],
				"wrong_hint": "请点击「自摸」。",
			},
		],
	},
	{
		"id": "pat_clean_dragon_seven",
		"index": 17,
		"chapter": "patterns",
		"title": "清龙七对（封顶至尊牌型）",
		"score_tag": "+64分",
		"goal_short": "全同花色 + 龙七对，达成安顺捉鸡最高牌型「清龙七对（+64分）」",
		"rule_summary": "安顺捉鸡第一大牌型：全手牌为同一种花色（门清无碰杠），构成 7 对且胡牌张正好凑成第 4 张相同牌，基础牌型分直冲 +64 分！",
		"verify": {"must_win": true, "expected_pattern": "clean_dragon_seven_pairs"},
		"examples": [
			{
				"label": "组合 1：全万字清龙七对（单吊第 4 张 9万）",
				"melds": [],
				"hand": ["wan1", "wan1", "wan3", "wan3", "wan5", "wan5", "wan6", "wan6", "wan8", "wan8", "wan9", "wan9", "wan9"],
				"win_tile": "wan9",
				"note": "同花色门清 5 对 + 3 张 9万，补出第 4 张 9万 即登顶。",
			},
			{
				"label": "组合 2：全条子带一对幺鸡清龙七对",
				"melds": [],
				"hand": ["tiao1", "tiao1", "tiao2", "tiao2", "tiao4", "tiao4", "tiao6", "tiao6", "tiao8", "tiao8", "tiao9", "tiao9", "tiao9"],
				"win_tile": "tiao9",
				"note": "全条 64 分大牌再攥一对幺鸡，胡出往往一局定胜负。",
			},
			{
				"label": "组合 3：全筒子双四张清龙七对（3333筒 + 9999筒）",
				"melds": [],
				"hand": ["tong1", "tong1", "tong3", "tong3", "tong3", "tong3", "tong5", "tong5", "tong8", "tong8", "tong9", "tong9", "tong9"],
				"win_tile": "tong9",
				"note": "同花色双四张且胡在第 4 张 9筒 上，同时具备八筒鸡，实战梦幻终极胡牌！",
			},
		],
		"dealer": 0,
		"red": 1,
		"white": 2,
		"seat_hands": [
			["tiao1", "tiao1", "tiao2", "tiao2", "tiao4", "tiao4", "tiao6", "tiao6", "tiao8", "tiao8", "tiao9", "tiao9", "wan5"],
			[],
			[],
			[],
		],
		"head_draws": ["tiao9", "wan3", "tong4", "wan7", "tiao9"],
		"tail_draws": [],
		"setup_moves": [],
		"opponent_script": [],
		"player_steps": [
			{
				"prompt": "第 1 步：刚摸进第 3 张「9条」！打掉唯一杂牌「5万」专等第 4 张 9条",
				"allowed_actions": ["discard"],
				"allowed_tiles": ["wan5"],
				"hint_tiles": ["wan5"],
				"wrong_hint": "请打出杂色「5万」，留全条等待第 4 张 9条！",
			},
			{
				"prompt": "第 2 步：终极一摸——第 4 张 9条 到手！点击「自摸」收官「清龙七对（+64分）」！",
				"allowed_actions": ["self_win"],
				"allowed_tiles": [],
				"hint_tiles": [],
				"wrong_hint": "请直接点击「自摸」（不要开暗杠），完成全部教学关卡！",
			},
		],
	},
]


static func get_stage(stage_id: String) -> Dictionary:
	for s in ALL_STAGES:
		if str(s.id) == stage_id:
			return s
	return {}


static func next_stage_id(stage_id: String) -> String:
	for i in ALL_STAGES.size():
		if str(ALL_STAGES[i].id) == stage_id and i + 1 < ALL_STAGES.size():
			return str(ALL_STAGES[i + 1].id)
	return ""


static func stage_ids() -> Array[String]:
	var ids: Array[String] = []
	for s in ALL_STAGES:
		ids.append(str(s.id))
	return ids


static func stages_in_chapter(chapter_id: String) -> Array:
	var list: Array = []
	for s in ALL_STAGES:
		if str(s.chapter) == chapter_id:
			list.append(s)
	return list
